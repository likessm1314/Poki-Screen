// Isolated iOS simulator fixture for the production bar. No microphone, account, or capture.
import SwiftUI

enum AppLocalization {
    static var language: String { Bundle.main.preferredLocalizations.first ?? "en" }
}

@MainActor
final class VoiceModel {
    let canShareScreen = true
    func stop() {}
}

struct AppAudioCapture {
    static let shared = AppAudioCapture()
    var runningScreen: Bool? = nil
    var screen: Bool? = nil
    var screenFailed = false
    let screenUses = 12
    var isTransitioning: Bool { screen != nil && runningScreen == nil }
    let buffer: Bool? = nil
    func stopScreen() {}
    func chooseScreen(onStopped: @escaping () -> Void) {}
}

@main
struct VoiceScreenBarPreview: App {
    private let voice = VoiceModel()
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 0) {
                ForEach([ColorScheme.light, .dark], id: \.self) { mode in
                    VStack(spacing: 14) {
                        VoiceScreenSharingBar(voice: voice)
                        VoiceScreenSharingBar(voice: voice, capture: .init(screen: true))
                        VoiceScreenSharingBar(voice: voice, capture: .init(runningScreen: true, screen: true))
                        VoiceScreenSharingBar(voice: voice, capture: .init(screenFailed: true))
                    }
                    .frame(maxWidth: 358)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Tint.page.ignoresSafeArea())
                    .environment(\.colorScheme, mode)
                }
            }
        }
    }
}
