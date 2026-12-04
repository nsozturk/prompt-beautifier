#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_CONFIG="${1:-release}"
APP_NAME="PromptBeautifier"
APP_BUNDLE="${ROOT_DIR}/dist/${APP_NAME}.app"

cd "${ROOT_DIR}"

echo "[build] Building ${APP_NAME} (${BUILD_CONFIG})..."
swift build -c "${BUILD_CONFIG}"

BIN_PATH="$(swift build -c "${BUILD_CONFIG}" --show-bin-path)/${APP_NAME}"
if [[ ! -x "${BIN_PATH}" ]]; then
  echo "[error] Built binary not found at ${BIN_PATH}" >&2
  exit 1
fi

echo "[bundle] Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

# Consistent ad-hoc signing with fixed bundle identifier so macOS TCC/Accessibility
# is as stable as possible across rebuilds without requiring a paid Developer ID.
codesign --force --deep --sign - --identifier "dev.lamma.prompt-beautifier" "${APP_BUNDLE}"

# Refresh macOS Services cache so right-click -> Services -> Beautify Prompt appears immediately
/System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true

echo "[done] Built and signed: ${APP_BUNDLE}"
echo "       Run with: open \"${APP_BUNDLE}\""
