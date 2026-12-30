import SwiftUI

struct VoiceView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var close: (() -> Void)?
    var embedded = false
    @AppStorage(FieldDictation.buttonKey) private var dictationButton = FieldDictation.buttonShown
    @State private var modelVersion = ModelKeys.saved
    @State private var pickingModel: ModelUse?

    private var voice: VoiceModel { app.voice }

    var body: some View {
        if embedded {
            form
        } else {
            NavigationStack {
                form.settingsPage()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { if let close { close() } else { dismiss() } }
                        }
                    }
            }
        }
    }

    private var form: some View {
        let _ = modelVersion
        return ScrollView {
            VStack(spacing: 18) {
                HStack(spacing: 14) {
                    Image(systemName: "waveform").font(.title2.bold()).foregroundStyle(.white)
                        .frame(width: 50, height: 50).background(.teal.gradient, in: Circle())
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Fast Voice").font(.headline)
                        Text("Start speaking to act. Opening a familiar app can begin before you finish.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16).modifier(SettingsCardSurface())
                .accessibilityIdentifier("voice.mode.fast")
                group("Voice Pipeline") {
                    FastVoiceTranscriptionSettingsSection(storage: app.storage)
                    VoiceRowDivider()
                    modelButton(.chat)
                }
                preferences
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 34)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(AppLocalization.text("Voice Interaction"))
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: ModelKeys.changed)) { _ in modelVersion = ModelKeys.saved }
        .sheet(item: $pickingModel) { use in
            VoiceModelChoices(use: use, storage: app.storage)
        }
    }

    private func group<Rows: View>(_ title: LocalizedStringKey, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.allo(size: 14.5, relativeTo: .subheadline, .bold))
                .foregroundStyle(.secondary).padding(.horizontal, 14).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: rows)
                .font(.allo(.callout))
                .modifier(SettingsCardSurface())
        }
    }

    private func modelButton(_ use: ModelUse) -> some View {
        let execution = use == .chat
        let name = execution ? executionModel : liveModel
        let signIn = !execution && name == nil && ModelAccounts.chatGPTVoiceStatus(storage: app.storage) == .signInAgain
        return Button { pickingModel = use } label: {
            VoiceSettingsRow(title: execution ? Text("Execution Model") : Text("Voice Model"),
                             symbol: execution ? "sparkles" : "waveform", warns: name == nil) {
                HStack(spacing: 7) {
                    if let name {
                        Circle().fill(Tint.green).frame(width: 7, height: 7)
                        Text(verbatim: name)
                    } else if signIn {
                        VoiceWarning(title: "Sign In Again")
                    } else {
                        VoiceWarning(title: "Missing Model")
                    }
                    VoiceChevron()
                }
            }
        }
        .buttonStyle(PressedDimStyle())
        .accessibilityIdentifier(execution ? "voice.executionModel" : "voice.liveModel")
    }

    private var executionModel: String? {
        ModelKeys.hasUsableKey(in: app.storage) ? ModelKeys.selectedShortModelName(in: app.storage) : nil
    }

    private var liveModel: String? {
        if voice.usesChatGPTSubscription {
            return ModelAccounts.chatGPTVoiceStatus(storage: app.storage) == .active ? "ChatGPT" : nil
        }
        if let account = VoiceDirect.account(in: app.storage) {
            let id = ModelCatalog.voiceModelID(for: account, storage: app.storage)
            return ModelCatalog.voiceChoices(for: account, storage: app.storage).first { $0.id == id }?.name ?? id
        }
        return voice.bridge == nil ? nil : AppLocalization.text("Voice bridge")
    }

    private var speakerRoute: LiveVoiceRoute? {
        if voice.usesChatGPTSubscription { return .chatgpt }
        guard let account = VoiceDirect.account(in: app.storage) else { return nil }
        return account == .gemini ? .gemini : .realtimeAPI
    }

    private var speakerRow: some View {
        let route = speakerRoute
        return NavigationLink {
            if let route { LiveVoicePickerView(route: route) }
        } label: {
            VoiceSettingsRow(title: Text("Playback Voice"), symbol: "mic") {
                HStack(spacing: 7) {
                    if let route {
                        Text(verbatim: VoiceCatalog.voice(for: route, in: app.storage).displayName)
                        VoiceChevron()
                    } else {
                        Text("Not Available")
                    }
                }
            }
        }
        .buttonStyle(PressedDimStyle())
        .disabled(route == nil)
        .accessibilityIdentifier("voice.speaker")
    }

    private var preferences: some View {
        @Bindable var voice = voice
        return group("Input and Shortcuts") {
            Toggle(isOn: $dictationButton) { SettingsLabel("Dictation Button in Message Field", systemImage: "mic.fill") }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .accessibilityIdentifier("voice.dictationButton")
            VoiceRowDivider()
            Toggle(isOn: $voice.muted) { SettingsLabel("Mute Voice Replies", systemImage: "speaker.slash.fill") }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .accessibilityIdentifier("voice.mute")
            VoiceRowDivider()
            NavigationLink {
                Form { ActionButtonSection() }
                    .navigationTitle(AppLocalization.text(LocalizedStringResource("Action Button", table: "Entry")))
                    .settingsPage()
            } label: {
                VoiceSettingsRow(title: Text("Action Button", tableName: "Entry"), symbol: "button.programmable") {
                    HStack(spacing: 7) {
                        Text("Poki Voice", tableName: "Entry")
                        VoiceChevron()
                    }
                }
            }
            .buttonStyle(PressedDimStyle())
            .accessibilityIdentifier("voice.actionButton")
        }
    }
}

struct VoiceRowDivider: View {
    var body: some View { Divider().padding(.leading, 56) }
}

struct VoiceChevron: View {
    var body: some View {
        Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
    }
}

struct VoiceWarning: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title).font(.allo(.caption, .semibold)).foregroundStyle(Tint.amberInk)
            .padding(.horizontal, 10).padding(.vertical, 4).background(Tint.amberSoft, in: .capsule)
    }
}

struct VoiceSettingsRow<Value: View>: View {
    let title: Text
    let symbol: String
    var warns = false
    var neutral = false
    @ViewBuilder var value: Value
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: symbol, warns: warns, neutral: neutral)
            TitleValueLayout(inline: !typeSize.isAccessibilitySize, truncatesValue: false) {
                title.foregroundStyle(Color(.label))
                value.font(.allo(.callout)).foregroundStyle(Color(.secondaryLabel))
                title.fixedSize().hidden().accessibilityHidden(true)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(.rect)
    }
}

private struct VoiceModelChoices: View {
    let use: ModelUse
    let storage: PokiStorage
    @Environment(\.dismiss) private var dismiss
    @State private var version = ModelKeys.saved

    var body: some View {
        let _ = version
        let selected = ModelPicks.current(use, storage: storage)
        NavigationStack {
            List {
                ForEach(ModelPicks.groups(use, storage: storage)) { group in
                    Section {
                        ForEach(group.items) { item in
                            Button {
                                ModelPicks.pick(item.pick, for: use, storage: storage)
                                dismiss()
                            } label: {
                                HStack {
                                    Text(verbatim: item.name).foregroundStyle(Color(.label))
                                    Spacer()
                                    if selected == item.pick { Image(systemName: "checkmark") }
                                }
                            }
                            .accessibilityAddTraits(selected == item.pick ? .isSelected : [])
                        }
                    } header: { Text(verbatim: group.name) }
                }
                Section {
                    NavigationLink { ModelSettingsView().settingsPage() } label: { Text("Manage Models") }
                }
            }
            .settingsPage()
            .navigationTitle(use == .chat ? AppLocalization.text("Execution Model") : AppLocalization.text("Voice Model"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onReceive(NotificationCenter.default.publisher(for: ModelKeys.changed)) { _ in version = ModelKeys.saved }
        }
        .presentationDetents([.medium, .large])
    }
}
