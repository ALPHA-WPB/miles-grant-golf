import SwiftUI
import AuthenticationServices
import MGGKit

struct ProfileView: View {
    @AppStorage("clubTracking") private var clubTracking = false
    @AppStorage("slopeAuto") private var slopeAuto = true
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var history: [Round] = []
    @State private var historyProblem: NetworkProblem?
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
                    Section("Recent rounds") {
                        if history.isEmpty {
                            if let p = historyProblem {
                                Label { Text(p.message) } icon: { Image(systemName: p == .offline ? "wifi.slash" : "exclamationmark.triangle") }
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("No finished rounds yet.").foregroundStyle(.secondary)
                            }
                        }
                        ForEach(history) { r in
                            HStack {
                                Text(r.displayTitle)
                                Spacer()
                                if let d = r.playedAt {
                                    Text(d, format: .dateTime.month(.abbreviated).day().year()).foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                } else {
                    Section {
                        Button { signIn("apple") } label: { Label("Sign in with Apple", systemImage: "apple.logo") }
                        Button { signIn("google") } label: { Label("Sign in with Google", systemImage: "g.circle") }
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
                Section("Tees") {
                    Picker("Your tees", selection: $model.tee) {
                        ForEach(TeeKind.allCases) { Text($0.label).tag($0) }
                    }
                }
                Section {
                    Toggle("Club tracking", isOn: $clubTracking).tint(MG.gold)
                    Toggle("Green slope near the green", isOn: $slopeAuto).tint(MG.gold)
                } header: {
                    Text("Settings")
                } footer: {
                    Text("Club tracking asks which club you hit after each measured shot, then suggests a club for the distance you have left. Green slope shows an approximate slope map when you're within about 40 yards of the green.")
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
                guard model.user != nil else { history = []; historyProblem = nil; return }
                do { history = try await model.api.roundHistory(); historyProblem = nil }
                catch { historyProblem = NetworkProblem(error) }
            }
        }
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
