import SwiftUI
import AuthenticationServices
import MGGKit

struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var history: [Round] = []
    @State private var historyProblem: NetworkProblem?

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                if let user = model.user {
                    Section("Signed in") {
                        LabeledContent("Name", value: user.displayName)
                        LabeledContent("Email", value: user.email)
                        Button("Sign out", role: .destructive) { Task { await model.signOut() } }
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
                Section("Tees") {
                    Picker("Your tees", selection: $model.tee) {
                        ForEach(TeeKind.allCases) { Text($0.label).tag($0) }
                    }
                }
                Section {
                    Text("Unofficial app. Not affiliated with Miles Grant Country Club.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Me")
            .task(id: model.user?.id) {
                guard model.user != nil else { history = []; historyProblem = nil; return }
                do { history = try await model.api.roundHistory(); historyProblem = nil }
                catch { historyProblem = NetworkProblem(error) }
            }
        }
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
