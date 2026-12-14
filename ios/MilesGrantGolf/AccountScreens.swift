import SwiftUI
import AuthenticationServices
import MGGKit

// MARK: - Sign in

/// Apple / Google (web sign-in), email + password, and Face ID when a password was saved. Used by the Me tab
/// and the mid-round "save this round" sheet.
struct SignInOptions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var showEmail = false
    var onDone: () -> Void = {}

    var body: some View {
        VStack(spacing: 10) {
            if let email = PasswordVault.savedEmail, let bio = PasswordVault.biometryName {
                Button { Task { await faceID() } } label: {
                    Label("Sign in with \(bio)", systemImage: bio == "Touch ID" ? "touchid" : "faceid")
                }
                .buttonStyle(OpeningButtonStyle(gold: true))
                .accessibilityHint("Signs in as \(email)")
            }
            Button { web("apple") } label: { Label("Continue with Apple", systemImage: "apple.logo") }
                .buttonStyle(OpeningButtonStyle(gold: true))
            Button { web("google") } label: { Label("Continue with Google", systemImage: "g.circle.fill") }
                .buttonStyle(OpeningButtonStyle(gold: true))
            Button { showEmail = true } label: { Label("Email and password", systemImage: "envelope.fill") }
                .buttonStyle(OpeningButtonStyle(gold: false))
        }
        .sheet(isPresented: $showEmail) { EmailSignInView { showEmail = false; onDone() } }
    }

    private func web(_ provider: String) {
        Task {
            do {
                let url = try await webAuth.authenticate(using: model.api.signInURL(provider: provider),
                                                         callback: .customScheme(APIClient.callbackScheme),
                                                         preferredBrowserSession: .shared, additionalHeaderFields: [:])
                await model.signedIn(callback: url)
                if model.user != nil { onDone() }
            } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            } catch {
                model.message = NetworkProblem(error).message
            }
        }
    }

    private func faceID() async {
        guard let c = await PasswordVault.read() else { return }
        do {
            _ = try await model.api.passwordLogin(email: c.email, password: c.password)
            await model.passwordSignedIn(email: c.email, password: c.password)
            onDone()
        } catch {
            model.message = (error as? APIError)?.message ?? NetworkProblem(error).message
        }
    }
}

/// Email + password: sign in, create an account, or reset with a 6-digit code emailed to you.
struct EmailSignInView: View {
    enum Mode: String, CaseIterable { case signIn = "Sign in", register = "Create account", reset = "Forgot password" }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .signIn
    @State private var name = ""
    @State private var email = PasswordVault.savedEmail ?? ""
    @State private var password = ""
    @State private var code = ""
    @State private var codeSent = false
    @State private var busy = false
    @State private var problem: String?
    @State private var note: String?
    /// Member or guest: required to create an account (owner, 2026-12-13).
    @State private var playerType: PlayerType?
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("", selection: $mode) { ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                }
                Section {
                    if mode == .register {
                        TextField("Your name", text: $name).textContentType(.name)
                        PlayerTypePicker(selection: $playerType)
                    }
                    TextField("Email", text: $email)
                        .textContentType(.username).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    if mode == .reset && codeSent {
                        TextField("6-digit code", text: $code).textContentType(.oneTimeCode).keyboardType(.numberPad)
                    }
                    if mode != .reset || codeSent {
                        SecureField(mode == .signIn ? "Password" : "New password (8+ characters)", text: $password)
                            .textContentType(mode == .signIn ? .password : .newPassword)
                    }
                } footer: {
                    switch mode {
                    case .signIn: Text("Same account as www.milesgrant.golf. You stay signed in on this phone.")
                    case .register: Text("iPhone can suggest a strong password and save it to your Keychain. If you already use Apple or Google with this email, this adds a password to that account.")
                    case .reset: Text(codeSent ? "Type the code from the email (it works for 15 minutes) and choose a new password." : "We'll email you a 6-digit code.")
                    }
                }
                .listRowBackground(MG.panel)
                Section {
                    Button { Task { await submit() } } label: {
                        HStack { Spacer(); if busy { ProgressView() } else { Text(buttonTitle).bold() }; Spacer() }
                    }
                    .disabled(busy || !ready)
                    .listRowBackground(MG.gold.opacity(ready ? 1 : 0.4))
                    .foregroundStyle(.black)
                    if let problem { Text(problem).foregroundStyle(MG.red).font(.footnote).listRowBackground(Color.clear) }
                    if let note { Text(note).foregroundStyle(MG.mist).font(.footnote).listRowBackground(Color.clear) }
                }
            }
            .mgList()
            .navigationTitle("Email sign-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onChange(of: mode) { _, _ in problem = nil; note = nil; codeSent = false; password = ""; code = "" }
        }
    }

    private var buttonTitle: String {
        switch mode {
        case .signIn: "Sign in"
        case .register: "Create account"
        case .reset: codeSent ? "Set new password" : "Email me a code"
        }
    }

    private var ready: Bool {
        let e = email.contains("@") && email.contains(".")
        switch mode {
        case .signIn: return e && !password.isEmpty
        case .register: return e && password.count >= 8 && playerType != nil
        case .reset: return e && (!codeSent || (code.count == 6 && password.count >= 8))
        }
    }

    private func submit() async {
        busy = true; problem = nil; note = nil
        defer { busy = false }
        let e = email.trimmingCharacters(in: .whitespaces).lowercased()
        do {
            switch mode {
            case .signIn: _ = try await model.api.passwordLogin(email: e, password: password)
            case .register: _ = try await model.api.passwordRegister(email: e, password: password, name: name, playerType: playerType)
            case .reset:
                if !codeSent {
                    try await model.api.passwordResetRequest(email: e)
                    codeSent = true
                    note = "If that email has an account, a code is on its way."
                    return
                }
                _ = try await model.api.passwordReset(email: e, code: code, password: password)
            }
            await model.passwordSignedIn(email: e, password: password)
            onDone()
        } catch {
            problem = (error as? APIError)?.message ?? NetworkProblem(error).message
        }
    }
}

/// "Are you a Miles Grant member or a guest?" Two big buttons; one must be picked.
struct PlayerTypePicker: View {
    @Binding var selection: PlayerType?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Are you a Miles Grant member or a guest?").font(.subheadline.bold())
            HStack(spacing: 10) {
                ForEach(PlayerType.allCases, id: \.self) { t in
                    Button { selection = t } label: {
                        Label(t.label, systemImage: selection == t ? "checkmark.circle.fill" : "circle")
                            .font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .foregroundStyle(selection == t ? .black : MG.cream)
                            .background(selection == t ? MG.gold : MG.deep, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .tapSound(.click)
                    .accessibilityAddTraits(selection == t ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Asked once after signing in when the account doesn't say yet (Apple/Google sign-ups, older accounts).
struct PlayerTypeSheet: View {
    @Environment(AppModel.self) private var model
    @State private var choice: PlayerType?
    @State private var busy = false
    @State private var problem: String?
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.crop.circle.badge.questionmark").font(.system(size: 44)).foregroundStyle(MG.gold)
            Text("One quick question").font(.system(size: 24, weight: .heavy)).foregroundStyle(MG.cream)
            Text("It helps us understand who uses the app. You can change it later in Me.")
                .font(.callout).foregroundStyle(MG.mist).multilineTextAlignment(.center)
            PlayerTypePicker(selection: $choice).foregroundStyle(MG.cream)
            Button {
                guard let choice else { return }
                busy = true
                Task {
                    defer { busy = false }
                    if await model.savePlayerType(choice) { problem = nil } else { problem = "Couldn't save. Check your connection and try again." }
                }
            } label: {
                HStack { Spacer(); if busy { ProgressView() } else { Text("Save").bold() }; Spacer() }
                    .padding(.vertical, 12).foregroundStyle(.black)
                    .background(MG.gold.opacity(choice == nil ? 0.4 : 1), in: RoundedRectangle(cornerRadius: 12))
            }
            .tapSound(.click)
            .disabled(choice == nil || busy)
            if let problem { Text(problem).font(.footnote).foregroundStyle(MG.red) }
        }
        .padding(24)
        .frame(maxHeight: .infinity)
        .background(MG.deep)
        .interactiveDismissDisabled()
        .presentationDetents([.medium])
    }
}

/// Mid-round prompt for guests (after 4-5 holes).
struct SaveRoundSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "trophy.fill").font(.system(size: 40)).foregroundStyle(MG.gold)
            Text("Sign in to save this round and your stats").font(.system(size: 22, weight: .heavy)).multilineTextAlignment(.center)
                .foregroundStyle(MG.cream)
            Text("Your holes so far are uploaded as soon as you sign in. Yardages keep working either way.")
                .font(.system(size: 15)).foregroundStyle(MG.mist).multilineTextAlignment(.center)
            SignInOptions { dismiss() }
            Button("Not now") { dismiss() }.font(.system(size: 16, weight: .bold)).foregroundStyle(MG.mist).padding(.top, 4)
        }
        .padding(20)
        .frame(maxHeight: .infinity)
        .background { GrassBackground(scrim: 0.7).ignoresSafeArea() }
        .presentationDetents([.large])
    }
}

// MARK: - History

/// One past round, hole by hole: score, putts and measured shots.
struct RoundDetailView: View {
    @Environment(AppModel.self) private var model
    let round: HistoryRound

    var body: some View {
        List {
            Section {
                HStack {
                    VStack(alignment: .leading) {
                        Text(round.round.displayTitle).font(.headline)
                        if let d = round.round.playedAt { Text(d, format: .dateTime.weekday(.wide).month().day().year()).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("\(round.total)").font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(MG.gold)
                        Text(toParText).font(.caption.bold()).foregroundStyle(MG.mist)
                    }
                }
                let putts = round.holes.compactMap(\.putts)
                if !putts.isEmpty { LabeledContent("Putts", value: "\(putts.reduce(0, +))") }
                let shots = round.holes.flatMap { $0.shots ?? [] }
                if let long = shots.map(\.yards).max(), long > 0 { LabeledContent("Longest measured shot", value: "\(long) yds") }
            }
            .listRowBackground(MG.panel)
            Section("Hole by hole") {
                HStack {
                    Text("Hole").frame(width: 44, alignment: .leading)
                    Text("Par").frame(width: 36)
                    Text("Score").frame(width: 50)
                    Text("Putts").frame(width: 44)
                    Text("Shots").frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(round.holes, id: \.hole) { h in
                    let par = model.course.hole(h.hole)?.par
                    HStack {
                        Text("\(h.hole)").frame(width: 44, alignment: .leading)
                        Text(par.map(String.init) ?? "–").frame(width: 36).foregroundStyle(.secondary)
                        Text(h.strokes.map(String.init) ?? "–").bold().frame(width: 50)
                            .foregroundStyle(scoreColor(h.strokes, par: par))
                        Text(h.putts.map(String.init) ?? "–").frame(width: 44)
                        Text(shotText(h)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                }
            }
            .listRowBackground(MG.panel)
        }
        .mgList()
        .navigationTitle("Round")
    }

    private var toParText: String {
        let par = round.holes.compactMap { h in h.strokes.flatMap { _ in model.course.hole(h.hole)?.par } }.reduce(0, +)
        guard par > 0 else { return "" }
        let d = round.total - par
        return d == 0 ? "Even" : d > 0 ? "+\(d)" : "\(d)"
    }

    private func scoreColor(_ s: Int?, par: Int?) -> Color {
        guard let s, let par else { return MG.cream }
        return s < par ? MG.player : s > par + 1 ? MG.red : s > par ? MG.orange : MG.cream
    }

    private func shotText(_ h: HistoryHole) -> String {
        guard let shots = h.shots, !shots.isEmpty else { return "" }
        return shots.map { s in s.club.map { "\($0) \(s.yards)" } ?? "\(s.yards)" }.joined(separator: " · ")
    }
}

/// Every past round; tap one for hole by hole.
struct RoundHistoryList: View {
    @Environment(AppModel.self) private var model
    @State private var rounds: [HistoryRound] = []
    @State private var problem: NetworkProblem?
    @State private var loading = true

    var body: some View {
        List {
            if rounds.isEmpty {
                if loading { ProgressView() }
                else if let problem { Text(problem.message).foregroundStyle(.secondary) }
                else { Text("No finished rounds yet.").foregroundStyle(.secondary) }
            }
            ForEach(rounds) { r in
                NavigationLink { RoundDetailView(round: r) } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(r.round.displayTitle)
                            if let d = r.round.playedAt { Text(d, format: .dateTime.month(.abbreviated).day().year()).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Text("\(r.total)").font(.title3.bold()).foregroundStyle(MG.gold).monospacedDigit()
                    }
                }
            }
            .listRowBackground(MG.panel)
        }
        .mgList()
        .navigationTitle("Round history")
        .task {
            do { rounds = try await model.api.roundHistoryDetail(); problem = nil } catch { problem = NetworkProblem(error) }
            loading = false
        }
    }
}

// MARK: - Friends

struct FriendsView: View {
    @Environment(AppModel.self) private var model
    @State private var links: [FriendLink] = []
    @State private var scores: [FriendScore] = []
    @State private var email = ""
    @State private var note: String?
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Friend's email", text: $email)
                        .textContentType(.emailAddress).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Add") { Task { await add() } }.bold().disabled(!email.contains("@"))
                }
                if let note { Text(note).font(.footnote).foregroundStyle(MG.mist) }
            } header: { Text("Add a friend") } footer: {
                Text("They need an MG GOLF account. Friends compare scores; you don't play in the same round.")
            }
            let incoming = links.filter(\.incoming)
            if !incoming.isEmpty {
                Section("Requests") {
                    ForEach(incoming) { l in
                        HStack {
                            Text(l.friend.full_name)
                            Spacer()
                            Button("Accept") { Task { try? await model.api.acceptFriend(id: l.id); await load() } }.bold().foregroundStyle(MG.gold)
                            Button("Decline") { Task { try? await model.api.removeFriend(id: l.id); await load() } }.foregroundStyle(MG.mist)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            Section("Compare scores") {
                if scores.count <= 1 && links.filter({ $0.status == "accepted" }).isEmpty {
                    Text("Add a friend to compare average and best scores.").foregroundStyle(.secondary)
                }
                ForEach(scores.sorted { ($0.eighteen?.avg ?? 999) < ($1.eighteen?.avg ?? 999) }) { s in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.me ? "\(s.full_name) (you)" : s.full_name).font(.headline).foregroundStyle(s.me ? MG.gold : MG.cream)
                        HStack(spacing: 14) {
                            if let e = s.eighteen { Text("18: avg \(e.avg, specifier: "%.1f") · best \(e.best) · \(e.rounds) rds") }
                            if let n = s.nine { Text("9: avg \(n.avg, specifier: "%.1f") · best \(n.best)") }
                            if s.eighteen == nil && s.nine == nil { Text("No full rounds yet") }
                        }
                        .font(.caption).foregroundStyle(MG.mist).monospacedDigit()
                    }
                }
            }
            let mine = links.filter { !$0.incoming }
            if !mine.isEmpty {
                Section("Friends") {
                    ForEach(mine) { l in
                        HStack {
                            Text(l.friend.full_name)
                            Spacer()
                            if l.status == "pending" { Text("Invited").font(.caption).foregroundStyle(.secondary) }
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) { Task { try? await model.api.removeFriend(id: l.id); await load() } }
                            Button("Block") { Task { try? await model.api.removeFriend(id: l.id, block: true); await load() } }.tint(.gray)
                        }
                    }
                }
            }
            if let problem { Text(problem).foregroundStyle(MG.red).font(.footnote) }
        }
        .listRowBackground(MG.panel)
        .mgList()
        .navigationTitle("Friends")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            async let l = model.api.friends()
            async let s = model.api.friendScores()
            (links, scores) = try await (l, s)
            problem = nil
        } catch { problem = (error as? APIError)?.message ?? NetworkProblem(error).message }
    }

    private func add() async {
        do {
            let r = try await model.api.addFriend(email: email.trimmingCharacters(in: .whitespaces))
            note = r.status == "accepted" ? "You're now friends." : "Request sent. They'll see it on their Friends screen."
            email = ""
            await load()
        } catch { note = (error as? APIError)?.message ?? NetworkProblem(error).message }
    }
}

// MARK: - Admin

struct AdminView: View {
    @Environment(AppModel.self) private var model
    @State private var stats: AdminStats?
    @State private var pins: [AdminPinRequest] = []
    @State private var messages: [AdminMessage] = []
    @State private var problem: String?
    @AppStorage("showPerformance") private var showPerformance = false

    var body: some View {
        List {
            if let problem { Text(problem).foregroundStyle(MG.red) }
            Section {
                // Big tiles with white outlines (owner, list 4 item 10).
                TileGrid {
                    NavigationLink { AdminMembersView() } label: {
                        MGTile(title: "Members", subtitle: "Who's signed up", icon: "person.3.fill", tint: .cyan, photo: .top, height: 110)
                    }
                    NavigationLink { AdminUsageMapView() } label: {
                        MGTile(title: "Usage map", subtitle: "Where people play", icon: "map.fill", tint: .green, photo: .bottom, height: 110)
                    }
                    NavigationLink { AdminPerformanceView() } label: {
                        MGTile(title: "Performance", subtitle: "Phones, fps, crashes", icon: "speedometer", tint: .orange, photo: .leading, height: 110)
                    }
                    Button { showPerformance.toggle() } label: {
                        MGTile(title: showPerformance ? "Performance on" : "Show performance", subtitle: showPerformance ? "Tap to hide" : "Live on the 3D hole",
                               icon: showPerformance ? "gauge.with.dots.needle.67percent" : "gauge.with.dots.needle.0percent",
                               tint: showPerformance ? .green : .gray, photo: .trailing, height: 110)
                    }
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            } footer: {
                Text("Show performance puts live frame rate, frame time, app memory and heat over the 3D hole, on this phone only.")
            }
            if let s = stats {
                Section("Totals") {
                    row("Members", "\(s.users.total)" + (s.users.today > 0 ? " (+\(s.users.today) today)" : ""))
                    if let t = s.users.by_type {
                        row("Club members · guests", "\(t["member"] ?? 0) · \(t["guest"] ?? 0)" + ((t["unknown"] ?? 0) > 0 ? " · \(t["unknown"]!) not set" : ""))
                    }
                    if let a = s.admins_excluded, a > 0 {
                        row("Admins left out of these numbers", "\(a)")
                    }
                    row("Rounds completed", "\(s.rounds_completed_all_time)")
                    row("Last 30 days: members", "\(s.last_30_days.member_players) players · \(s.last_30_days.member_rounds) rounds")
                    row("Last 30 days: guests", "\(s.last_30_days.guest_devices) phones · \(s.last_30_days.guest_rounds) rounds")
                    row("Lightning alerts on", "\(s.push.alerts_on) of \(s.push.devices) phones")
                    if let a = s.active_members {
                        row("Active members", "\(a.last_7_days ?? 0) this week · \(a.last_30_days ?? 0) in 30 days")
                    }
                    if let r = s.repeat_players, let n = r.players, n > 0 {
                        row("Came back for another round", "\(r.repeat_players ?? 0) of \(n) players")
                    }
                    if let m = s.average_round_minutes, m > 0 {
                        row("Average round", "\(Int(m) / 60) h \(Int(m) % 60) min")
                    }
                    if let st = s.rounds_by_status, !st.isEmpty {
                        row("Rounds", st.map { "\($0.n) \(($0.status ?? "other").replacingOccurrences(of: "_", with: " "))" }.joined(separator: " · "))
                    }
                    if let p = s.usage_map_points { row("Usage map points", "\(p)") }
                }
                if let busy = s.busiest_holes_30d, !busy.isEmpty {
                    Section("Busiest holes (30 days)") {
                        bars(busy.prefix(18).map { ("Hole \($0.hole)", $0.n, 0) })
                    }
                }
                if let wd = s.rounds_by_weekday_90d, !wd.isEmpty {
                    Section("Rounds by day of the week (90 days)") {
                        bars((0...6).map { d in (Self.weekdays[d], wd.first { $0.weekday == d }?.rounds ?? 0, 0) })
                    }
                }
                if let f = s.feature_use_30d, !f.isEmpty {
                    Section("Features used (30 days, members · guests)") {
                        bars(f.prefix(20).map { (Self.featureName($0.name), $0.by_members ?? 0, max(0, $0.uses - ($0.by_members ?? 0))) },
                             labelWidth: 110)
                    }
                }
                Section("Signups per week") { bars(s.users.signups_by_week.map { (short($0.key), $0.count, 0) }) }
                Section("Players per week (members · guests)") { bars(s.players_by_week.map { (short($0.week), $0.members, $0.guests) }) }
                Section("Rounds per day (30 days)") { bars(s.rounds_by_day.suffix(14).map { (short($0.day), $0.members ?? 0, $0.guests ?? 0) }) }
                Section("Busy hours (Eastern)") {
                    bars(s.busy_hours_et.filter { $0.count > 0 }.map { (hourText($0.hour), $0.count, 0) })
                }
                Section("Average score per hole") {
                    ForEach(s.hole_averages, id: \.hole) { h in
                        let par = model.course.hole(h.hole)?.par ?? 4
                        row("Hole \(h.hole) (par \(par))", String(format: "%.2f  (%+.2f)", h.avg_strokes, h.avg_strokes - Double(par)))
                    }
                }
                Section("Sign-in methods") { ForEach(s.sign_in_methods, id: \.provider) { row($0.provider.capitalized, "\($0.users)") } }
                Section("App versions") { ForEach(s.app_versions, id: \.version) { row($0.version, "\($0.devices)") } }
                Section("iOS versions") { ForEach(s.os_versions, id: \.version) { row($0.version, "\($0.devices)") } }
            } else if problem == nil {
                ProgressView()
            }
            Section("Pin requests") {
                if pins.isEmpty { Text("None waiting.").foregroundStyle(.secondary) }
                ForEach(pins) { p in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Hole \(p.hole)").font(.headline)
                        Text(String(format: "%.6f, %.6f", p.lat, p.lng) + (p.accuracy_m.map { String(format: " · ±%.0f m", $0) } ?? ""))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        HStack {
                            Button("Approve") { Task { await review(p, true) } }.buttonStyle(.borderedProminent).tint(MG.gold).foregroundStyle(.black)
                            Button("Reject") { Task { await review(p, false) } }.buttonStyle(.bordered)
                        }
                    }
                }
            }
            Section("Messages") {
                if messages.isEmpty { Text("No messages.").foregroundStyle(.secondary) }
                ForEach(messages) { m in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            if m.read_at == nil { Circle().fill(MG.gold).frame(width: 8, height: 8) }
                            Text(m.name ?? "Someone").font(.headline)
                            Spacer()
                            Text(m.created_at.map { String($0.prefix(10)) } ?? "").font(.caption).foregroundStyle(.secondary)
                        }
                        Text(m.message).font(.subheadline)
                        if let r = m.reply_to { Text("Reply to: \(r)").font(.caption).foregroundStyle(MG.mist).textSelection(.enabled) }
                    }
                }
            }
        }
        .listRowBackground(MG.panel)
        .mgList()
        .navigationTitle("Admin")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            async let s = model.api.adminStats()
            async let p = model.api.adminPinRequests()
            async let m = model.api.adminMessages(markRead: true)
            (stats, pins, messages) = try await (s, p, m)
            problem = nil
        } catch { problem = (error as? APIError)?.message ?? NetworkProblem(error).message }
    }

    private func review(_ p: AdminPinRequest, _ approve: Bool) async {
        try? await model.api.reviewPinRequest(id: p.id, approve: approve)
        if approve { await model.refreshPins() }
        await load()
    }

    private func row(_ a: String, _ b: String) -> some View {
        LabeledContent(a) { Text(b).monospacedDigit() }
    }

    private func short(_ isoDay: String) -> String {
        let p = isoDay.split(separator: "-")
        return p.count == 3 ? "\(Int(p[1]) ?? 0)/\(Int(p[2]) ?? 0)" : isoDay
    }

    private func hourText(_ h: Int) -> String { h == 0 ? "12a" : h < 12 ? "\(h)a" : h == 12 ? "12p" : "\(h - 12)p" }

    static let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    /// "view_from_here" -> "View from here".
    static func featureName(_ n: String) -> String {
        let s = n.replacingOccurrences(of: "_", with: " ")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// Simple horizontal bars: label, members (gold), guests (blue).
    private func bars(_ items: [(String, Int, Int)], labelWidth: CGFloat = 44) -> some View {
        let top = max(1, items.map { $0.1 + $0.2 }.max() ?? 1)
        return VStack(spacing: 4) {
            if items.isEmpty { Text("No data yet.").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                HStack(spacing: 6) {
                    Text(it.0).font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: labelWidth, alignment: .leading).foregroundStyle(.secondary)
                    GeometryReader { g in
                        HStack(spacing: 0) {
                            Rectangle().fill(MG.gold).frame(width: g.size.width * CGFloat(it.1) / CGFloat(top))
                            Rectangle().fill(MG.blue).frame(width: g.size.width * CGFloat(it.2) / CGFloat(top))
                        }
                    }
                    .frame(height: 12)
                    Text(it.2 > 0 ? "\(it.1)·\(it.2)" : "\(it.1)").font(.caption.monospacedDigit()).frame(width: 46, alignment: .trailing)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Pin request

/// "If the pin has moved, stand over the cup and tap Request new pin": two GPS fixes 5 seconds apart, averaged.
struct PinRequestSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    enum Step { case ready, first, waiting(Int), sending, done(String), failed(String) }
    @State private var step: Step = .ready

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "flag.fill").font(.system(size: 38)).foregroundStyle(MG.gold)
            Text("Request new pin · Hole \(model.currentHole)").font(.system(size: 21, weight: .heavy)).foregroundStyle(MG.cream)
            Group {
                switch step {
                case .ready: Text("If the pin has moved, stand right over the cup, then tap Request new pin. Hold still for 5 seconds while the phone takes two GPS fixes.")
                case .first: Text("Taking the first fix…")
                case .waiting(let n): Text("Hold still… \(n)").font(.system(size: 28, weight: .heavy)).monospacedDigit()
                case .sending: Text("Sending…")
                case .done(let s): Text(s)
                case .failed(let s): Text(s).foregroundStyle(MG.red)
                }
            }
            .font(.system(size: 16)).foregroundStyle(MG.mist).multilineTextAlignment(.center)
            switch step {
            case .ready, .failed:
                Button("Request new pin") { Task { await run() } }.buttonStyle(OpeningButtonStyle(gold: true))
                Button("Cancel") { dismiss() }.foregroundStyle(MG.mist)
            case .done:
                Button("Done") { dismiss() }.buttonStyle(OpeningButtonStyle(gold: true))
            default:
                ProgressView().tint(MG.gold)
            }
        }
        .padding(22)
        .presentationDetents([.medium])
        .presentationBackground { GrassBackground(scrim: 0.72) }
    }

    private func run() async {
        step = .first
        guard let a = model.gps else { step = .failed("No GPS fix yet. Try again in a moment."); return }
        let accA = model.location.accuracyMeters
        for n in stride(from: 5, through: 1, by: -1) {
            step = .waiting(n)
            try? await Task.sleep(for: .seconds(1))
        }
        guard let b = model.gps else { step = .failed("Lost the GPS fix. Try again."); return }
        if Geo.yards(a, b) > 6 { step = .failed("The two fixes were too far apart. Stand still over the cup and try again."); return }
        let avg = Coordinate(lat: (a.lat + b.lat) / 2, lng: (a.lng + b.lng) / 2)
        let acc = [accA, model.location.accuracyMeters].compactMap { $0 }.max()
        step = .sending
        do {
            let r = try await model.api.requestPin(hole: model.currentHole, at: avg, accuracyMeters: acc,
                                                   deviceId: model.user == nil ? AppModel.deviceId : nil)
            model.usageEvent("pin_request", hole: model.currentHole)
            if r.status == "set" {
                await model.refreshPins()
                step = .done("Thanks! Another golfer agreed, so the pin is updated for everyone.")
            } else {
                step = .done("Thanks! The pin updates when another golfer confirms it, or when it's reviewed.")
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            step = .failed((error as? APIError)?.message ?? NetworkProblem(error).message)
        }
    }
}

#if DEBUG
/// Simulator checks only: `-MGGDemoSheet email|save|pin|perf|pdf|detail` opens that screen at launch.
struct DemoSheetHost: ViewModifier {
    @State private var which: String? = UserDefaults.standard.string(forKey: "MGGDemoSheet")
    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { which != nil }, set: { if !$0 { which = nil } })) {
            switch which {
            case "email": EmailSignInView {}
            case "save": SaveRoundSheet()
            case "pin": PinRequestSheet()
            case "perf": NavigationStack { AdminPerformanceView(demo: true) }
            case "about": AboutView().background(GrassBackground(scrim: 0.6).ignoresSafeArea())
            case "access": AccessibilitySettingsView().background(GrassBackground(scrim: 0.6).ignoresSafeArea())
            case "more": MoreScreen(onFinish: {}, onShowLastRound: {})
            case "friends": NavigationStack { FriendsHome().toolbar(.hidden, for: .navigationBar) }
            case "me": ProfileView()
            case "code": NavigationStack { MyGolfCodeView(inSheet: true, demo: FriendCode(code: "DEMO1234567890ABCDEFGHJK", url: "https://www.milesgrant.golf/api/invite/DEMO1234567890ABCDEFGHJK", name: "Sample Golfer")) }
            default:
                NavigationStack {
                    RoundDetailView(round: HistoryRound(id: "demo", round_type: "front9", start_time: "2026-12-11T13:00:00Z", end_time: "2026-12-11T15:10:00Z", tee_selection: "white",
                        holes: (1...9).map { h in HistoryHole(hole: h, strokes: [5, 4, 6, 3, 5, 4, 4, 5, 3][h - 1], putts: [2, 2, 3, 1, 2, 2, 1, 2, 2][h - 1],
                            shots: h % 2 == 1 ? [ShotUpload(from: .init(lat: 0, lng: 0), to: .init(lat: 0, lng: 0), yards: 231, club: "Driver"),
                                                ShotUpload(from: .init(lat: 0, lng: 0), to: .init(lat: 0, lng: 0), yards: 148, club: "7i")] : nil) },
                        total: 39))
                }
            }
        }
    }
}
/// Builds the Email round PDF for a made-up front nine (shots along each hole) and saves it to Documents.
struct DemoPDFMaker: View {
    @Environment(AppModel.self) private var model
    @State private var done = "Making…"
    var body: some View {
        Text(done).task {
            var shots: [Int: [TrackedShot]] = [:]
            for h in model.course.holes.prefix(9) {
                let t = h.tee(.mens).coordinate, g = h.green
                shots[h.number] = [0.0, 0.55, 0.9].map { f in
                    TrackedShot(hole: h.number, time: .now, location: Coordinate(lat: t.lat + (g.lat - t.lat) * f + (f == 0.55 ? 0.0002 : 0),
                                                                                 lng: t.lng + (g.lng - t.lng) * f),
                                source: .manual, kind: .full, yards: nil)
                }
            }
            let strokes = Dictionary(uniqueKeysWithValues: (1...9).map { ($0, [5, 4, 6, 3, 5, 4, 4, 5, 3][$0 - 1]) })
            let round = FinishedRound(type: .front9, tee: .mens, strokes: strokes, putts: [:], handicapIndex: nil, shots: shots,
                                      startedAt: Date().addingTimeInterval(-7200), weather: "82° sunny")
            let r = RoundReport(round: round, course: model.course)
            if let url = await RoundPDF.make(for: r, course: model.course) {
                let dest = URL.documentsDirectory.appendingPathComponent("demo-round.pdf")
                try? FileManager.default.removeItem(at: dest)
                try? FileManager.default.copyItem(at: url, to: dest)
                done = "Saved"
            } else { done = "Failed" }
        }
    }
}
#endif
