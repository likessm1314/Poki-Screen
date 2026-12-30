#if os(iOS) && (canImport(ScreenCaptureKit) || SCREEN_BAR_PREVIEW)
import SwiftUI

/// A display session, not a microphone control. Both actions remain reachable at large type sizes.
@available(iOS 27, *)
struct ScreenPanel: View {
    enum State { case idle, waiting, local, automatic, failed, unavailable, limited, retry }
    let state: State
    var collected = 0
    var used = 0
    var understood = 0
    var details = false
    var start: () -> Void = {}
    var stop: () -> Void = {}
    var inspect: () -> Void = {}

    private var running: Bool { state != .idle && state != .failed && state != .waiting }
    private var color: Color {
        switch state {
        case .idle: .indigo
        case .automatic, .local: Tint.greenInk
        default: .orange
        }
    }
    private var title: LocalizedStringKey {
        switch state {
        case .idle: "Screen sharing"
        case .waiting: "Waiting for iOS"
        case .local: "Sharing on request"
        case .automatic: "ChatGPT is observing"
        case .failed: "Screen sharing unavailable"
        case .unavailable: "Waiting for automation"
        case .limited: "Sharing on request only"
        case .retry: "Recognition will retry"
        }
    }

    private var summary: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: running ? "eye.fill" : "rectangle.on.rectangle")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(color)
                if running {
                    Circle().fill(Tint.green).frame(width: 10, height: 10)
                        .overlay(Circle().stroke(.background, lineWidth: 2))
                }
            }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    if details { Image(systemName: "chevron.up").font(.caption2.bold()) }
                }
                if running {
                    HStack(spacing: 5) {
                        Text("Captured")
                        Text(verbatim: "\(collected)")
                        Text("Taken")
                        Text(verbatim: "\(used)")
                        Text("Analyzed")
                        Text(verbatim: "\(understood)")
                    }
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                } else {
                    Text(state == .waiting ? LocalizedStringKey("Confirm on your iPhone") : LocalizedStringKey("Chat and Fast Voice"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var action: some View {
        if running || state == .waiting {
            Button(role: .destructive, action: stop) {
                Label(state == .waiting ? LocalizedStringKey("Cancel") : LocalizedStringKey("Stop"), systemImage: "stop.fill")
                    .font(.subheadline.bold()).fixedSize()
            }
            .accessibilityIdentifier("voice.stopScreen")
            .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(.red)
        } else {
            Button(action: start) {
                Text("Share Screen").font(.subheadline.bold()).fixedSize()
            }
            .accessibilityIdentifier("voice.startScreen")
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(.indigo)
        }
    }

    @ViewBuilder private var status: some View {
        if details { Button(action: inspect) { summary }.buttonStyle(.plain) } else { summary }
    }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { status.fixedSize(); Spacer(minLength: 0); action }
            VStack(alignment: .leading, spacing: 10) { status; action }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
            shape.fill(.thinMaterial)
                .overlay(shape.fill(LinearGradient(colors: [color.opacity(0.09), color.opacity(0.015)],
                                                   startPoint: .leading, endPoint: .trailing)))
                .overlay(shape.strokeBorder(color.opacity(0.16), lineWidth: 1))
        }
    }
}

#if !SCREEN_BAR_PREVIEW
@available(iOS 27, *)
struct VoiceScreenSharingBar: View {
    let app: AppModel
    let mayPrompt: Bool
    private let capture = AppAudioCapture.shared
    private let session = ScreenCompanion.shared
    @AppStorage(ScreenCompanion.preference) private var suggest = true
    @Environment(\.scenePhase) private var phase
    @State private var asking = false
    @State private var inspecting = false

    private var state: ScreenPanel.State {
        if capture.runningScreen != nil {
            if session.waitingForPhone { return .unavailable }
            if session.pace.limitReached { return .limited }
            if session.pace.failures > 0 { return .retry }
            return session.automatic ? .automatic : .local
        }
        if capture.screen != nil { return .waiting }
        return capture.screenFailed ? .failed : .idle
    }

    private var shouldOffer: Bool {
        suggest && mayPrompt && phase == .active && app.setupReadyForUse && !app.ownerPaused &&
        !app.passcodeConfirmationPending && app.approvals.isEmpty && capture.screen == nil &&
        !capture.isTransitioning && capture.buffer == nil && !app.probeDriven
    }

    var body: some View {
        ScreenPanel(state: state, collected: session.collected, used: capture.screenUses,
                    understood: session.pace.done, details: session.latest != nil,
                    start: { session.offered = true; asking = true },
                    stop: { ScreenCompanion.stop() }, inspect: { inspecting = true })
        .disabled(capture.buffer != nil)
        .task(id: shouldOffer) {
            guard shouldOffer, !session.offered else { return }
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            guard !Task.isCancelled, shouldOffer, !session.offered, !asking else { return }
            session.offered = true
            asking = true
        }
        .confirmationDialog("Share your entire screen?", isPresented: $asking, titleVisibility: .visible) {
            if ScreenCompanion.available(app) {
                Button("Share and analyze with ChatGPT") { session.start(app: app, analyze: true) }
            }
            Button("Share on request") { session.start(app: app, analyze: false) }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Sharing continues without the microphone. Notifications may be visible. Automatic analysis sends changed pictures to ChatGPT even when silent, at most once every 4 seconds, and uses your quota. On request, pictures go to your model only during tasks. Stop here or in iOS.")
        }
        .sheet(isPresented: $inspecting) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Recent observation").font(.title3.bold())
                        if let note = session.latest { Text(verbatim: note) }
                        Text("Observations may be out of date. Up to 3 are kept for 60 seconds while sharing. Automatic analysis pauses after 60 results or 3 errors.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Stop Sharing", role: .destructive) { ScreenCompanion.stop(); inspecting = false }
                            .buttonStyle(.bordered)
                    }.padding()
                }.toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { inspecting = false } }
                }
            }.presentationDetents([.medium, .large])
        }
        .onChange(of: session.active) { _, active in if !active { inspecting = false } }
    }
}
#endif
#endif
