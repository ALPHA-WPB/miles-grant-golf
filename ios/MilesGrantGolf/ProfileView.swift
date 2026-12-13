import SwiftUI
import AVFoundation
import AuthenticationServices
import MGGKit

struct ProfileView: View {
    @AppStorage("clubTracking") private var clubTracking = false
    @AppStorage("slopeAuto") private var slopeAuto = true
    @AppStorage("tournamentMode") private var tournamentMode = false
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var account = AccountSettings()
    @State private var handicapText = ""
    @FocusState private var handicapFocused: Bool
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var deleteProblem: String?

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form { Group {
                if let user = model.user {
                    Section("Signed in") {
                        LabeledContent("Name", value: user.displayName)
                        LabeledContent("Email", value: user.email)
                        Picker("I'm a", selection: Binding(
                            get: { PlayerType(rawValue: user.player_type ?? "") },
                            set: { t in if let t { Task { _ = await model.savePlayerType(t) } } })) {
                            Text("Not set").tag(PlayerType?.none)
                            ForEach(PlayerType.allCases, id: \.self) { Text($0.label).tag(PlayerType?.some($0)) }
                        }
                        Button("Sign out", role: .destructive) { Task { await model.signOut() } }
                    }
                    Section {
                        Button(role: .destructive) { confirmDelete = true } label: {
                            if deleting { ProgressView() } else { Text("Delete account") }
                        }
                        .disabled(deleting)
                        if let deleteProblem { Text(deleteProblem).font(.footnote).foregroundStyle(.red) }
                    } footer: {
                        Text("Permanently deletes your account, your rounds and scores from Miles Grant Golf. Other golfers keep the rounds you played with them, without your scores.")
                    }
                    Section("Your golf") {
                        NavigationLink { RoundHistoryList() } label: { Label("Round history", systemImage: "list.number") }
                        NavigationLink { FriendsView().onAppear { AppModel.shared.usageEvent("friends") } } label: { Label("Friends", systemImage: "person.2.fill") }
                        if model.isAdmin {
                            NavigationLink { AdminView() } label: { Label("Admin", systemImage: "chart.bar.xaxis") }
                        }
                    }
                } else {
                    Section {
                        SignInOptions().listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    } header: {
                        Text("Account")
                    } footer: {
                        Text("Same account as www.milesgrant.golf. Signing in saves your rounds and puts you on the leaderboard.")
                    }
                }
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
                Section("Tees") {
                    Picker("Your tees", selection: $model.tee) {
                        ForEach(TeeKind.allCases) { Text($0.label).tag($0) }
                    }
                }
                Section {
                    Toggle("Club tracking", isOn: $clubTracking).tint(MG.gold)
                    Toggle("Green slope near the green", isOn: $slopeAuto).tint(MG.gold).disabled(tournamentMode)
                    Toggle("Tournament mode", isOn: $tournamentMode).tint(MG.gold)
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
                    Text("Club tracking asks which club you hit after each measured shot, then suggests a club for the distance you have left. Green slope shows an approximate slope map when you're within about 40 yards of the green. Tournament mode hides plays-like distances, green slope and club suggestions, for events that don't allow them." + (model.user != nil ? " Weather alerts only come while you're playing a round." : ""))
                }
                Section {
                    Text("Unofficial app. Not affiliated with Miles Grant Country Club.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .listRowBackground(MG.panel)
            }
            .mgList()
            .navigationTitle("Me")
            .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete account", role: .destructive) {
                    deleting = true
                    Task { deleteProblem = await model.deleteAccount(); deleting = false }
                }
            } message: {
                Text("This permanently deletes your Miles Grant Golf account, rounds and scores. It can't be undone.")
            }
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

    private func signIn(_ provider: String) {
        Task {
            do {
                let url = try await webAuth.authenticate(using: model.api.signInURL(provider: provider),
                                                         callback: .customScheme(APIClient.callbackScheme),
                                                         preferredBrowserSession: .shared,
                                                         additionalHeaderFields: [:])
                await model.signedIn(callback: url)
            } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
                // user closed the sheet
            } catch {
                model.message = NetworkProblem(error).message
            }
        }
    }
}
