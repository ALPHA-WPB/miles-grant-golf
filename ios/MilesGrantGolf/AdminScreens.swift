import SwiftUI
import MapKit
import MGGKit

/// Admin > Members (owner, 2026-12-13): every account with its play numbers, searchable and sortable; tap for details.
struct AdminMembersView: View {
    @Environment(AppModel.self) private var model
    @State private var members: [AdminMember] = []
    @State private var search = ""
    @State private var sort = Sort.lastSeen
    @State private var problem: String?
    @State private var loaded = false

    enum Sort: String, CaseIterable, Identifiable { case name = "Name", lastSeen = "Last seen", rounds = "Rounds"; var id: String { rawValue } }

    private var shown: [AdminMember] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let list = q.isEmpty ? members : members.filter {
            ($0.name ?? "").lowercased().contains(q) || ($0.email ?? "").lowercased().contains(q)
        }
        switch sort {
        case .name: return list.sorted { ($0.name ?? "~").localizedCaseInsensitiveCompare($1.name ?? "~") == .orderedAscending }
        case .lastSeen: return list.sorted { ($0.last_seen ?? "") > ($1.last_seen ?? "") }
        case .rounds: return list.sorted { ($0.rounds ?? 0, $0.holes_scored ?? 0) > ($1.rounds ?? 0, $1.holes_scored ?? 0) }
        }
    }

    var body: some View {
        List {
            if let problem { Text(problem).foregroundStyle(MG.red) }
            Picker("Sort", selection: $sort) { ForEach(Sort.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            if loaded && shown.isEmpty { Text(search.isEmpty ? "No members yet." : "No one matches.").foregroundStyle(.secondary) }
            if !loaded && problem == nil { ProgressView() }
            ForEach(shown) { m in
                NavigationLink { AdminMemberDetail(member: m) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(m.name ?? "No name").font(.headline).foregroundStyle(MG.cream)
                            AdminTypeBadge(member: m)
                            Spacer()
                            Text("\(m.rounds ?? 0) rounds").font(.caption.monospacedDigit()).foregroundStyle(MG.gold)
                        }
                        if let e = m.email { Text(e).font(.caption).foregroundStyle(MG.mist) }
                        Text("Last seen " + AdminText.ago(m.last_seen) + " · joined " + AdminText.day(m.joined))
                            .font(.caption2).foregroundStyle(MG.mist.opacity(0.8))
                    }
                }
                .listRowBackground(MG.panel)
            }
        }
        .mgList()
        .searchable(text: $search, prompt: "Name or email")
        .navigationTitle(members.isEmpty ? "Members" : "Members (\(members.count))")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do { members = try await model.api.adminMembers(); problem = nil } catch {
            problem = (error as? APIError)?.message ?? NetworkProblem(error).message
        }
        loaded = true
    }
}

struct AdminMemberDetail: View {
    let member: AdminMember

    var body: some View {
        List {
            Section("Member") {
                row("Name", member.name ?? "—")
                row("Email", member.email ?? "—")
                row("Joined", AdminText.day(member.joined))
                row("Last seen", AdminText.ago(member.last_seen))
                row("Sign-in", (member.sign_in ?? []).map(AdminText.method).joined(separator: ", ").ifEmpty("—"))
            }
            .listRowBackground(MG.panel)
            Section("Golf") {
                row("Rounds", "\(member.rounds ?? 0) (\(member.rounds_completed ?? 0) completed)")
                row("Last played", AdminText.day(member.last_played))
                row("Holes scored", "\(member.holes_scored ?? 0)")
                row("Average strokes a hole", member.avg_strokes_per_hole.map { String(format: "%.2f", $0) } ?? "—")
                row("Average putts a hole", member.avg_putts_per_hole.map { String(format: "%.2f", $0) } ?? "—")
                row("Friends", "\(member.friends ?? 0)")
            }
            .listRowBackground(MG.panel)
            Section("Phone") {
                row("App version", member.app_version ?? "—")
                row("iOS", member.ios_version ?? "—")
                row("Alerts", (member.alerts_on ?? false) ? "On" : "Off")
            }
            .listRowBackground(MG.panel)
        }
        .mgList()
        .navigationTitle(member.name ?? "Member")
        .textSelection(.enabled)
    }

    private func row(_ a: String, _ b: String) -> some View { LabeledContent(a) { Text(b).monospacedDigit() } }
}

enum AdminText {
    static func date(_ iso: String?) -> Date? {
        guard let iso else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: iso) { return d }
        let s = DateFormatter()
        s.locale = Locale(identifier: "en_US_POSIX")
        s.timeZone = TimeZone(identifier: "UTC")
        s.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return s.date(from: iso) ?? { s.dateFormat = "yyyy-MM-dd"; return s.date(from: String(iso.prefix(10))) }()
    }

    static func day(_ iso: String?) -> String {
        guard let d = date(iso) else { return "—" }
        return d.formatted(.dateTime.month(.abbreviated).day().year())
    }

    static func ago(_ iso: String?) -> String {
        guard let d = date(iso) else { return "never" }
        return d.formatted(.relative(presentation: .named))
    }

    static func method(_ p: String) -> String {
        switch p { case "google": "Google"; case "apple": "Apple"; case "password": "Email"; default: p.capitalized }
    }
}

private extension String {
    func ifEmpty(_ s: String) -> String { isEmpty ? s : self }
}

/// Admin > Usage map (owner, 2026-12-13): where on the course the app is used, as a heat map on the satellite picture.
/// Built from anonymous on-course points only (no names, emails or devices), combined into 6 m cells.
struct AdminUsageMapView: View {
    @Environment(AppModel.self) private var model
    @State private var days = 30
    @State private var hole: Int? = nil
    @State private var map: AdminHeatmap?
    @State private var problem: String?
    @State private var camera: MapCameraPosition = .region(AdminUsageMapView.courseRegion)

    static let courseRegion = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 27.1482, longitude: -80.1782),
                                                 span: MKCoordinateSpan(latitudeDelta: 0.0135, longitudeDelta: 0.0205))

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Picker("Days", selection: $days) {
                    Text("30 days").tag(30); Text("90 days").tag(90); Text("1 year").tag(365)
                }
                .pickerStyle(.segmented)
                HStack {
                    Menu {
                        Button("Whole course") { hole = nil }
                        ForEach(1...18, id: \.self) { h in Button("Hole \(h)") { hole = h } }
                    } label: {
                        Label(hole.map { "Hole \($0)" } ?? "Whole course", systemImage: "flag")
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(MG.gold)
                    }
                    Spacer()
                    Text(map.map { "\($0.total_points) points" } ?? " ").font(.caption.monospacedDigit()).foregroundStyle(MG.mist)
                }
            }
            .padding(12)
            .background(MG.deep)

            ZStack(alignment: .bottom) {
                Map(position: $camera) {
                    if let cells = map?.cells {
                        let top = Double(max(1, cells.first?.count ?? 1))
                        let r = (map?.cell_m ?? 6) * 0.75
                        ForEach(Array(cells.prefix(1500).enumerated()), id: \.offset) { _, c in
                            MapCircle(center: CLLocationCoordinate2D(latitude: c.lat, longitude: c.lng), radius: r)
                                .foregroundStyle(Self.heat(Double(c.count) / top))
                        }
                    }
                }
                .mapStyle(.imagery)
                .mapControls { MapCompass() }

                legend.padding(10)
            }

            if let m = map, hole == nil {
                byHole(m.by_hole).padding(12).background(MG.deep)
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(MG.red).padding(8) }
        }
        .navigationTitle("Usage map")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(days)-\(hole ?? 0)") { await load() }
    }

    private var legend: some View {
        HStack(spacing: 6) {
            Text("Less").font(.caption2.bold())
            LinearGradient(colors: [Self.heat(0.05), Self.heat(0.35), Self.heat(0.7), Self.heat(1)], startPoint: .leading, endPoint: .trailing)
                .frame(width: 120, height: 8).clipShape(Capsule())
            Text("More").font(.caption2.bold())
            Text("· anonymous").font(.caption2).foregroundStyle(MG.mist)
        }
        .foregroundStyle(MG.cream)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.black.opacity(0.6), in: Capsule())
    }

    private func byHole(_ list: [AdminHeatmap.HolePoints]) -> some View {
        let top = max(1, list.map(\.points).max() ?? 1)
        return VStack(alignment: .leading, spacing: 4) {
            Text("Points by hole").font(.caption.bold()).foregroundStyle(MG.gold)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(list, id: \.hole) { h in
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 2).fill(MG.gold)
                            .frame(height: max(2, 44 * CGFloat(h.points) / CGFloat(top)))
                        Text("\(h.hole)").font(.system(size: 9).monospacedDigit()).foregroundStyle(MG.mist)
                    }
                    .frame(maxWidth: .infinity)
                    .onTapGesture { hole = h.hole }
                }
            }
            .frame(height: 60)
        }
        .accessibilityElement(children: .combine)
    }

    /// Cool to hot: dark blue, green, yellow, red; more see-through when quiet.
    static func heat(_ t: Double) -> Color {
        let t = min(1, max(0, t))
        let stops: [(Double, Double, Double)] = [(0.15, 0.35, 0.95), (0.1, 0.8, 0.45), (1.0, 0.86, 0.15), (0.95, 0.18, 0.12)]
        let x = t * Double(stops.count - 1), i = min(stops.count - 2, Int(x)), f = x - Double(i)
        let a = stops[i], b = stops[i + 1]
        return Color(red: a.0 + (b.0 - a.0) * f, green: a.1 + (b.1 - a.1) * f, blue: a.2 + (b.2 - a.2) * f).opacity(0.35 + 0.5 * t)
    }

    private func load() async {
        do {
            map = try await model.api.adminHeatmap(days: days, hole: hole)
            problem = nil
            if let h = hole.flatMap({ model.course.hole($0) }) {
                let box = LocalFrame.box(around: [h.tee(.champ).coordinate, h.green], marginMeters: 60)
                withAnimation {
                    camera = .region(MKCoordinateRegion(
                        center: CLLocationCoordinate2D(latitude: (box.south + box.north) / 2, longitude: (box.west + box.east) / 2),
                        span: MKCoordinateSpan(latitudeDelta: box.north - box.south, longitudeDelta: box.east - box.west)))
                }
            } else {
                withAnimation { camera = .region(Self.courseRegion) }
            }
        } catch { problem = (error as? APIError)?.message ?? NetworkProblem(error).message }
    }
}

/// Member / Guest / Admin tag on a row of Admin > Members (owner, 2026-12-13).
struct AdminTypeBadge: View {
    let member: AdminMember
    var body: some View {
        let (text, color): (String, Color) = member.is_admin == true ? ("ADMIN", MG.red)
            : member.player_type == "member" ? ("MEMBER", MG.gold)
            : member.player_type == "guest" ? ("GUEST", Color(red: 0.38, green: 0.65, blue: 0.98))
            : ("NOT SET", MG.mist)
        Text(text).font(.system(size: 9, weight: .heavy)).tracking(0.4)
            .foregroundStyle(color)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .overlay(Capsule().stroke(color, lineWidth: 1))
    }
}
