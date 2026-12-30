#!/bin/bash
set -euo pipefail
# SDK compile check, independent of the full app's Rust and Swift dependencies.
# Only the release build links the real phone and tool implementations.
selected="$(python3 scripts/release/release-toolchain.py select-xcode --manifest config/release-toolchain.json --format github-output)"
sudo xcode-select -s "$(sed -n 's/^developer-dir=//p' <<< "$selected")"
src=native/ios-app/Poki/Voice
mkdir -p build/capture-check
sed '/^import PokiCore$/d' "$src/VoiceScreenSharing.swift" > build/capture-check/VoiceScreenSharing.swift
cat > build/capture-check/Peers.swift <<'SWIFT'
import Foundation
struct PKInProcess {
    static func shared() -> Self { Self() }
    func screenLocked() -> Bool { false }
    func sharedScreenBundle() -> String? { nil }
}
struct VoicePhoneResult {
    static func detectWaitingForOwner(in text: String) -> Bool { false }
}
struct ToolResult {
    var jpeg, png: Data?
    var text = ""
    var isError = false, waitingForOwner = false, manualUnlockRequired = false
    var screenshotIsStale = false, automationAuthorizationDeclined = false
    var voiceFrameSize: CGSize?
    var readApp: String?
    var pictureQuality: Double?
    var evidenceSourceAt: Date?
}
final class AppAudioBuffer {
    static let sampleRate = 16_000
    func stop() {}
    func append(_ data: Data) {}
}
@available(iOS 27, *)
@MainActor func assertCaptureAvailable() {
    _ = AppAudioCapture.shared.runningScreen
}
SWIFT
xcrun --sdk iphoneos swiftc -typecheck -whole-module-optimization -target arm64-apple-ios18.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
  "$src/AppAudioCapture.swift" "$src/VoiceScreenFrames.swift" build/capture-check/*.swift
