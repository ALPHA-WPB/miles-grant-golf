import SwiftUI
import AVFoundation
import AuthenticationServices
import MGGKit

struct MeSettingsView: View {
    @AppStorage(AppMode.key) private var appMode = "pro"
    @AppStorage("clubTracking") private var clubTracking = false
    @AppStorage("slopeAuto") private var slopeAuto = true
    @AppStorage("tournamentMode") private var tournamentMode = false
    @AppStorage(ClubSuggest.key) private var clubSuggestOn = true
    @Environment(AppModel.self) private var model
    @State private var account = AccountSettings()
    @State private var handicapText = ""
    /// Change list 9: the automatic fly-through when a hole opens (per user; "Don't show again" turns it off).
    @State private var autoFly = true
    @FocusState private var handicapFocused: Bool

    var body: some View {
        @Bindable var model = model
        Group {
            Form { Group {
                Section {
                    HStack {
                        Text("Handicap index")
                        Spacer()
                        TextField("None", text: $handicapText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                            .focused($handicapFocused)
                            .submitLabel(.done)
                            .onSubmit(saveHandicap)
                            .accessibilityLabel("Handicap index")
                    }
                    if model.localHandicapIndex != nil {
                        Button("Clear handicap", role: .destructive) { model.localHandicapIndex = nil; handicapText = "" }
                    }
                } header: {
                    Text("Handicap")
                } footer: {
                    Text("Used for net scores, with each hole's handicap rating. Kept on this phone. For a plus handicap, type a minus sign (e.g. -1.2).")
                }
                Section {
                    NavigationLink { WatchSettingsView() } label: { Label("Apple Watch", systemImage: "applewatch") }
                } footer: {
                    Text("Main screen, at-ball reminders, swing detection, sound check, voice and club distances for the Watch app.")
                }
                Section {
                    Picker("App mode", selection: $appMode) {
                        Text("Simple").tag("simple")
                        Text("Pro").tag("pro")
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Simple or Pro")
                    VStack(alignment: .leading, spacing: 8) {
                        Label { Text(AppModeInfo.simple) } icon: { Image(systemName: "textformat.size.larger").foregroundStyle(MG.gold) }
                        Label { Text(AppModeInfo.pro) } icon: { Image(systemName: "cube.fill").foregroundStyle(MG.gold) }
                    }
                    .font(.subheadline).foregroundStyle(MG.cream)
                    .padding(.vertical, 4)
                }
                Section("Tees") {
                    Picker("Your tees", selection: $model.tee) {
                        ForEach(TeeKind.allCases) { Text($0.label).tag($0) }
                    }
                }
                Section {
                    if FeatureFlags.clubSelection {   // club picking is off for now (owner, 2026-12-20)
                        Toggle("Club tracking", isOn: $clubTracking).tint(MG.gold)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Club suggestions", isOn: $clubSuggestOn).tint(MG.gold)
                            .onChange(of: clubSuggestOn) { _, _ in UserDefaults.standard.set(true, forKey: ClubSuggest.askedKey) }
                        Text("Suggests a club for the distance you have left, under To pin and after Tap at ball. Off in Tournament mode.").font(.footnote).foregroundStyle(.secondary)
                    }
                    NavigationLink("Club distances") { ClubDistancesView() }
                    Toggle("Green slope near the green", isOn: $slopeAuto).tint(MG.gold)
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Play fly-through when a hole opens", isOn: $autoFly).tint(MG.gold)
                            .onAppear { autoFly = FlyPolicy.isOn(user: FlyPolicy.user(model.user)) }
                            .onChange(of: autoFly) { _, on in FlyPolicy.setOn(on, user: FlyPolicy.user(model.user)) }
                        Text("At most once a week on each hole. The FLY button plays it any time.").font(.footnote).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Tournament mode", isOn: $tournamentMode).tint(MG.gold)
                        Text(TournamentInfo.text).font(.footnote).foregroundStyle(.secondary)
                    }
                    NavigationLink {
                        VoicePickerView()
                    } label: {
                        LabeledContent("Voice", value: UserDefaults.standard.string(forKey: VoiceChoice.key).flatMap { AVSpeechSynthesisVoice(identifier: $0)?.name } ?? "Automatic")
                    }
                    if model.user != nil {
                        Toggle("Weather alerts", isOn: setting(\.notify_weather)).tint(MG.gold)
                        Toggle("Handicap and stats updates", isOn: setting(\.notify_stats)).tint(MG.gold)
                        Toggle("Friend requests", isOn: setting(\.notify_friends)).tint(MG.gold)
                    }
                } header: {
                    Text("Settings")
                } footer: {
                    Text("Club tracking asks which club you hit after each measured shot; after 3 shots with a club, suggestions use your real distance for it. Club distances sets your yardage for each club. Green slope shows an approximate slope map when you're within about 40 yards of the green. Tournament mode hides plays-like distances and club suggestions, for events that don't allow them. Green slope stays available." + (model.user != nil ? " Weather alerts only come while you're playing a round." : ""))
                }
                Section {
                    Text("Unofficial app. Not affiliated with Miles Grant Country Club.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .listRowBackground(MG.panel)
            }
            .mgList()
            .navigationTitle("Settings")
            .onAppear { handicapText = model.localHandicapIndex.map(Self.format) ?? "" }
            .onChange(of: handicapFocused) { _, focused in if !focused { saveHandicap() } }
            .task(id: model.user?.id) {
                guard model.user != nil, let s = try? await model.api.settings() else { return }
                account = s
                if s.club_tracking != clubTracking { clubTracking = s.club_tracking || clubTracking }
            }
            .onChange(of: clubTracking) { _, on in
                guard model.user != nil, account.club_tracking != on else { return }
                account.club_tracking = on
                Task { _ = try? await model.api.saveSettings(account) }
            }
        }
    }

    /// A server-side setting (signed in): changes are saved right away.
    private func setting(_ key: WritableKeyPath<AccountSettings, Bool>) -> Binding<Bool> {
        Binding(get: { account[keyPath: key] }, set: { v in
            account[keyPath: key] = v
            let s = account
            Task { if let saved = try? await model.api.saveSettings(s) { account = saved } }
        })
    }

    private static func format(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1))) }

    /// Accepts "12.4", "12,4", "+1.2" (a plus handicap) or "-1.2"; blank clears it.
    private func saveHandicap() {
        let raw = handicapText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if raw.isEmpty { model.localHandicapIndex = nil; return }
        let isPlus = raw.hasPrefix("+")
        guard let v = Double(isPlus ? String(raw.dropFirst()) : raw) else {
            handicapText = model.localHandicapIndex.map(Self.format) ?? ""
            return
        }
        let clamped = min(max(isPlus ? -v : v, Handicap.indexRange.lowerBound), Handicap.indexRange.upperBound)
        model.localHandicapIndex = (clamped * 10).rounded() / 10
        handicapText = Self.format(model.localHandicapIndex!)
    }

}
