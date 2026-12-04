import AppKit
import ApplicationServices
import Foundation

struct CapturedSelection: Sendable {
    let text: String
    let sourceAppName: String
    let sourceAppPID: pid_t
}

@MainActor
enum SelectionCaptureService {
    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func captureSelectedText() async -> CapturedSelection? {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let appName = frontApp?.localizedName ?? "Unknown App"
        let pid = frontApp?.processIdentifier ?? 0

        // 1. Try direct Accessibility API first (fast, does not touch clipboard)
        if let axText = readAXSelectedText(pid: pid), !axText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return CapturedSelection(text: axText, sourceAppName: appName, sourceAppPID: pid)
        }

        // 2. Fallback: save clipboard, synthesize Cmd+C, wait briefly for changeCount, restore clipboard
        let pasteboard = NSPasteboard.general
        let savedItems = snapshotPasteboard(pasteboard)
        let beforeCount = pasteboard.changeCount

        sendKeyCombo(keyCode: 8, flags: .maskCommand) // Cmd+C (virtual key 8 = 'C')

        var captured: String?
        for _ in 0..<12 {
            try? await Task.sleep(nanoseconds: 20_000_000) // 20ms x 12 = max 240ms
            if pasteboard.changeCount != beforeCount {
                captured = pasteboard.string(forType: .string)
                break
            }
        }

        restorePasteboard(pasteboard, items: savedItems)
        ClipboardWatcher.shared.markSelfWrite(text: nil, suppressSeconds: 0.8)

        guard let text = captured, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return CapturedSelection(text: text, sourceAppName: appName, sourceAppPID: pid)
    }

    static func pasteBack(_ text: String, targetAppPID: pid_t) async {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        // Mark as auto-generated so ClipboardWatcher won't re-trigger and Maccy stays clean if configured
        ClipboardWatcher.shared.markSelfWrite(text: text, suppressSeconds: 1.2)

        if targetAppPID > 0, let app = NSRunningApplication(processIdentifier: targetAppPID) {
            app.activate(options: [])
            try? await Task.sleep(nanoseconds: 120_000_000)
        }

        sendKeyCombo(keyCode: 9, flags: .maskCommand) // Cmd+V (virtual key 9 = 'V')
    }

    private static func readAXSelectedText(pid: pid_t) -> String? {
        guard pid > 0, isAccessibilityTrusted(prompt: false) else { return nil }
        let appElement = AXUIElementCreateApplication(pid)
        var focusedRef: CFTypeRef?
        let focusErr = AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focusedRef)
        guard focusErr == .success, let focused = focusedRef else { return nil }

        var selectedRef: CFTypeRef?
        let selErr = AXUIElementCopyAttributeValue(focused as! AXUIElement, kAXSelectedTextAttribute as CFString, &selectedRef)
        guard selErr == .success, let text = selectedRef as? String else { return nil }
        return text
    }

    private static func sendKeyCombo(keyCode: CGKeyCode, flags: CGEventFlags) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private static func snapshotPasteboard(_ pasteboard: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        guard let items = pasteboard.pasteboardItems else { return [] }
        return items.map { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            return dict
        }
    }

    private static func restorePasteboard(_ pasteboard: NSPasteboard, items: [[NSPasteboard.PasteboardType: Data]]) {
        guard !items.isEmpty else { return }
        pasteboard.clearContents()
        let pbItems: [NSPasteboardItem] = items.map { dict in
            let item = NSPasteboardItem()
            for (type, data) in dict {
                item.setData(data, forType: type)
            }
            // Tag restored snapshot as transient so Maccy does not record a duplicate history item
            item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
            item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"))
            return item
        }
        pasteboard.writeObjects(pbItems)
    }
}
