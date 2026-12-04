import AppKit
import Foundation
import PromptBeautifierCore

@MainActor
final class ServicesProvider: NSObject {
    private let onServiceRequest: @MainActor (String, String, pid_t, UUID?, Bool) -> Void

    init(onServiceRequest: @escaping @MainActor (String, String, pid_t, UUID?, Bool) -> Void) {
        self.onServiceRequest = onServiceRequest
        super.init()
    }

    private func handle(pboard: NSPasteboard, presetId: UUID?, showPresetPicker: Bool) {
        guard let text = pboard.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        let appName = front?.localizedName ?? "Right-Click Service"
        let pid = front?.processIdentifier ?? 0
        onServiceRequest(text, appName, pid, presetId, showPresetPicker)
    }

    @objc func beautifyDefaultService(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        handle(pboard: pboard, presetId: nil, showPresetPicker: false)
    }

    @objc func beautifyChoosePresetService(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        handle(pboard: pboard, presetId: nil, showPresetPicker: true)
    }

    @objc func beautifyCodingService(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        handle(pboard: pboard, presetId: UUID(uuidString: "11111111-1111-1111-1111-111111111101"), showPresetPicker: false)
    }

    @objc func beautifyVisualService(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        handle(pboard: pboard, presetId: UUID(uuidString: "11111111-1111-1111-1111-111111111102"), showPresetPicker: false)
    }

    @objc func beautifyCleanEnglishService(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        handle(pboard: pboard, presetId: UUID(uuidString: "11111111-1111-1111-1111-111111111103"), showPresetPicker: false)
    }

    @objc func beautifyRawUncensoredService(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        handle(pboard: pboard, presetId: UUID(uuidString: "11111111-1111-1111-1111-111111111104"), showPresetPicker: false)
    }
}
