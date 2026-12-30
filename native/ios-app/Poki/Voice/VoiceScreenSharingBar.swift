#if os(iOS) && (canImport(ScreenCaptureKit) || SCREEN_BAR_PREVIEW)
import SwiftUI

@available(iOS 27, *)
struct VoiceScreenSharingBar: View {
    let voice: VoiceModel
    var capture = AppAudioCapture.shared
    @State private var asking = false

    var body: some View {
        let running = capture.runningScreen != nil
        let pending = capture.screen != nil && !running
        HStack(spacing: 10) {
            Image(systemName: running ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle")
                .foregroundStyle(running ? Tint.green : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if running {
                    Text("Sharing Screen").fontWeight(.semibold)
                    HStack(spacing: 4) {
                        Text("Shared frames used")
                        Text(verbatim: String(capture.screenUses)).monospacedDigit()
                    }
                    .font(.allo(.footnote)).foregroundStyle(.secondary)
                } else if pending {
                    Text("Waiting for iOS")
                } else if capture.screenFailed {
                    Text("Screen sharing unavailable").foregroundStyle(.orange)
                } else {
                    Text("Up to 2 frames per second").foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if capture.screen != nil {
                Button(role: .destructive) { capture.stopScreen() } label: {
                    if running { Text("Stop & End Voice") } else { Text("Cancel") }
                }
                .accessibilityIdentifier("voice.stopScreen")
            } else {
                Button("Share Screen") { asking = true }
                    .disabled(!voice.canShareScreen || capture.isTransitioning || capture.buffer != nil)
                    .accessibilityIdentifier("voice.startScreen")
            }
        }
        .font(.allo(.callout))
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .padding(.vertical, 6)
        .padding(.horizontal, 12)
        .frame(minHeight: 50)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .alert("Share your entire screen?", isPresented: $asking) {
            Button("Cancel", role: .cancel) {}
            Button("Continue") {
                guard voice.canShareScreen else { return }
                let owner = voice
                capture.chooseScreen { [weak owner] in owner?.stop() }
            }
        } message: {
            Text("Poki keeps the latest picture in memory. When voice checks the screen, including while you speak, pictures may go to your model. Notifications can be visible. Stop sharing to end voice.")
        }
    }
}
#endif
