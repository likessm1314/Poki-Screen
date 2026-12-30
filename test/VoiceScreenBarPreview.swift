import SwiftUI

enum AppLocalization {
    static var language: String { Bundle.main.preferredLocalizations.first ?? "en" }
}

@main
struct VoiceScreenBarPreview: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 0) {
                ForEach([ColorScheme.light, .dark], id: \.self) { mode in
                    VStack(spacing: 12) {
                        ScreenPanel(state: .idle)
                        ScreenPanel(state: .waiting)
                        ScreenPanel(state: .automatic, collected: 35, used: 3, understood: 5, details: true)
                        ScreenPanel(state: .local, collected: 12, used: 2)
                    }
                    .frame(width: 354)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Tint.page.ignoresSafeArea())
                    .environment(\.colorScheme, mode)
                }
            }
        }
    }
}
