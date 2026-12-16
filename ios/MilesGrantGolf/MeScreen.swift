import SwiftUI
import MGGKit

/// The Me tab (owner, list 4 item 11): who you are as plain text (name, email underneath), editing behind Edit, then
/// big picture tiles, and Delete account at the very bottom with a clear warning.
struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @State private var editing = false
    @AppStorage(AppMode.key) private var appMode = "pro"
    @AppStorage("tournamentMode") private var tournamentMode = false
    @AppStorage(ClubSuggest.key) private var clubSuggestOn = true
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var deleteProblem: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    header
                    modeCard
                    tournamentCard
                    TileGrid {
                        if model.user != nil {
                            NavigationLink { RoundHistoryList() } label: {
                                MGTile(title: "Round history", subtitle: "Every round", icon: "clock.arrow.circlepath", tint: MG.gold, photo: .bottomLeading)
                            }
                            .tapSound(.click)
                            NavigationLink { FriendsHome() } label: {
                                MGTile(title: "Friends", subtitle: "Add and play together", icon: "person.2.fill", tint: .cyan, photo: .top)
                            }
                            .tapSound(.click)
                            NavigationLink { MyGolfCodeView() } label: {
                                MGTile(title: "My golf code", subtitle: "QR for friends", icon: "qrcode", tint: .white, photo: .trailing)
                            }
                            .tapSound(.click)
                        }
                        NavigationLink { HandicapView() } label: {
                            MGTile(title: "Handicap", subtitle: model.handicapIndex.map { "Index \(Self.one($0))" } ?? "Estimate yours",
                                   icon: "chart.line.uptrend.xyaxis", tint: .mint, photo: .leading)
                        }
                        .tapSound(.click)
                        NavigationLink { MeSettingsView() } label: {
                            MGTile(title: "Settings", subtitle: "Tees, voice, alerts", icon: "gearshape.fill", tint: .orange, photo: .bottom)
                        }
                        .tapSound(.click)
                        NavigationLink { WatchSettingsView() } label: {
                            MGTile(title: "Apple Watch", subtitle: "Watch app options", icon: "applewatch", tint: .green, photo: .topTrailing)
                        }
                        .tapSound(.click)
                        if model.isAdmin {
                            NavigationLink { AdminView() } label: {
                                MGTile(title: "Admin", subtitle: "Members, usage, performance", icon: "chart.bar.xaxis", tint: .yellow, photo: .center)
                            }
                            .tapSound(.click)
                        }
                    }
                    // Back to the opening screen, staying signed in (change list 10).
                    Button { NotificationCenter.default.post(name: .mggShowOpening, object: nil) } label: {
                        Label("Opening screen", systemImage: "house.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(MG.cream)
                            .frame(maxWidth: .infinity).frame(height: 52).mgCard(radius: 14)
                    }
                    .tapSound(.click)
                    if model.user != nil {
                        Button { Task { await model.signOut() } } label: {
                            Text("Sign out").font(.system(size: 18, weight: .bold)).foregroundStyle(MG.cream)
                                .frame(maxWidth: .infinity).frame(height: 52).mgCard(radius: 14)
                        }
                        .tapSound(.click)
                        .padding(.top, 8)
                    }
                    Text("Unofficial app. Not affiliated with Miles Grant Country Club.")
                        .font(.footnote).foregroundStyle(MG.mist).padding(.top, 4)
                    if model.user != nil {
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Group { if deleting { ProgressView() } else { Text("Delete account") } }
                                .font(.system(size: 16, weight: .bold)).foregroundStyle(MG.red)
                                .frame(maxWidth: .infinity).frame(height: 48)
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(MG.red.opacity(0.7), lineWidth: 1))
                        }
                        .tapSound(.click)
                        .disabled(deleting)
                        .padding(.top, 18)
                        if let deleteProblem { Text(deleteProblem).font(.footnote).foregroundStyle(MG.red) }
                    }
                }
                .padding(14)
            }
            .background(GrassBackground(scrim: 0.6).ignoresSafeArea())
            .navigationTitle("Me")
            .toolbar {
                if model.user != nil {
                    ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } }
                }
            }
            .sheet(isPresented: $editing) { MeEditSheet() }
            .alert("Delete your account?", isPresented: $confirmDelete) {
                Button("Delete everything", role: .destructive) {
                    deleting = true
                    Task { deleteProblem = await model.deleteAccount(); deleting = false }
                }
                Button("Keep my account", role: .cancel) {}
            } message: {
                Text("This fully deletes your MG GOLF account and ALL of its data: your rounds, scores, shots, friends and settings. It can't be undone.")
            }
        }
    }

    /// Tournament mode, explained where you switch it (owner, 2026-12-14: in Me, not on Play).
    private var tournamentCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $tournamentMode) { Text("Tournament mode").font(.headline).foregroundStyle(MG.cream) }.tint(MG.gold)
            Text(TournamentInfo.text).font(.subheadline).foregroundStyle(MG.cream.opacity(0.85))
            Divider().overlay(MG.cream.opacity(0.2))
            // Club suggestions on/off in the profile too (change list 10).
            Toggle(isOn: Binding(get: { clubSuggestOn }, set: { clubSuggestOn = $0; UserDefaults.standard.set(true, forKey: ClubSuggest.askedKey) })) {
                Text("Club suggestions").font(.headline).foregroundStyle(MG.cream)
            }.tint(MG.gold)
            Text("A club for the distance you have left. Set your yardages in Settings > Club distances.").font(.subheadline).foregroundStyle(MG.cream.opacity(0.85))
        }
        .padding(16).mgCard()
    }

    /// Simple or Pro, explained right where you choose it (owner, 23:40).
    private var modeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Simple or Pro").font(.headline).foregroundStyle(MG.cream)
            Picker("App mode", selection: $appMode) {
                Text("Simple").tag("simple")
                Text("Pro").tag("pro")
            }
            .pickerStyle(.segmented)
            Label { Text(AppModeInfo.simple) } icon: { Image(systemName: "textformat.size.larger").foregroundStyle(MG.gold) }
                .opacity(appMode == "simple" ? 1 : 0.7)
            Label { Text(AppModeInfo.pro) } icon: { Image(systemName: "cube.fill").foregroundStyle(MG.gold) }
                .opacity(appMode == "simple" ? 0.7 : 1)
        }
        .font(.subheadline).foregroundStyle(MG.cream)
        .padding(16).mgCard()
    }

    @ViewBuilder private var header: some View {
        if let u = model.user {
            HStack(spacing: 14) {
                Text(Self.initials(u.displayName)).font(.system(size: 26, weight: .black)).foregroundStyle(.black)
                    .frame(width: 64, height: 64).background(MG.gold, in: Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 1.5))
                VStack(alignment: .leading, spacing: 3) {
                    Text(u.displayName).font(.system(size: 24, weight: .heavy)).foregroundStyle(MG.cream).lineLimit(1).minimumScaleFactor(0.7)
                    if !DailyOpeningScreen.isRelay(u.email) {
                        Text(u.email).font(.system(size: 15)).foregroundStyle(MG.mist).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    if (u.full_name ?? "").isEmpty {
                        Button("Add your name") { editing = true }.font(.system(size: 15, weight: .bold)).foregroundStyle(MG.gold)
                    }
                    if let t = PlayerType(rawValue: u.player_type ?? "") {
                        Text(t.label).font(.system(size: 13, weight: .bold)).foregroundStyle(MG.gold)
                            .padding(.horizontal, 8).padding(.vertical, 2).overlay(Capsule().stroke(MG.gold, lineWidth: 1))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .mgCard()
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Sign in").font(.title2.bold()).foregroundStyle(MG.cream)
                Text("Same account as www.milesgrant.golf. Signing in saves your rounds, puts you on the leaderboard and lets you add friends.")
                    .font(.subheadline).foregroundStyle(MG.mist)
                SignInOptions()
            }
            .padding(16)
            .mgCard()
        }
    }

    static func initials(_ name: String) -> String {
        let parts = name.split(separator: " ").prefix(2)
        let s = parts.compactMap { $0.first.map(String.init) }.joined().uppercased()
        return s.isEmpty ? "⛳" : s
    }

    static func one(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1))) }
}

/// Me > Edit: what changes about you (member or guest). Your name comes from your sign-in.
struct MeEditSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var saving = false
    @State private var problem: String?

    private func save() {
        saving = true
        Task { problem = await model.saveDisplayName(name); saving = false }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let user = model.user {
                    Section {
                        TextField("Your name", text: $name)
                            .textContentType(.name).textInputAutocapitalization(.words).submitLabel(.done)
                            .onSubmit(save)
                        if name.trimmingCharacters(in: .whitespaces) != user.displayName {
                            Button(saving ? "Saving…" : "Save name", action: save).disabled(saving)
                        }
                        if let problem { Text(problem).foregroundStyle(MG.red) }
                    } header: {
                        Text("Your name")
                    } footer: {
                        Text("Shown to friends, on shared scorecards and on the leaderboard.")
                    }
                    Section {
                        LabeledContent("Email", value: user.email)
                    } footer: {
                        Text("Your email comes from how you signed in.")
                    }
                    Section("About you") {
                        Picker("I'm a", selection: Binding(
                            get: { PlayerType(rawValue: user.player_type ?? "") },
                            set: { t in if let t { Task { _ = await model.savePlayerType(t) } } })) {
                            Text("Not set").tag(PlayerType?.none)
                            ForEach(PlayerType.allCases, id: \.self) { Text($0.label).tag(PlayerType?.some($0)) }
                        }
                    }
                }
            }
            .mgList()
            .onAppear { name = model.user?.full_name ?? model.user?.displayName ?? "" }
            .navigationTitle("Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
