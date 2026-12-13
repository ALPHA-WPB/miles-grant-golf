import SwiftUI
import MGGKit

/// Admin > Performance (owner, change list 5): every member's phone performance from GET /api/admin/diagnostics.
/// fps green 55+, yellow 40–54, red under 40; heat normal / orange (serious) / red (critical).
struct AdminPerformanceView: View {
    @Environment(AppModel.self) private var model
    var user: AdminDiagnostics.Person? = nil
    /// Simulator screenshots only: made-up numbers instead of the server's.
    var demo = false
    @State private var data: AdminDiagnostics?
    @State private var days = 30
    @State private var problem: String?

    var body: some View {
        List {
            if let problem { Text(problem).foregroundStyle(MG.red) }
            Picker("Period", selection: $days) {
                Text("7 days").tag(7); Text("30 days").tag(30); Text("90 days").tag(90); Text("1 year").tag(365)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            if let d = data {
                if d.pending == true { Text("Collecting starts with this version; nothing has come in yet.").foregroundStyle(.secondary) }
                if let t = d.totals { totals(t) }
                if user == nil, let devs = d.by_device, !devs.isEmpty {
                    Section("By phone model") {
                        ForEach(devs, id: \.self) { x in
                            perfRow(Self.phoneName(x.device_model), fps: x.fps_avg, low: x.fps_low, mem: x.mem_mb, peak: x.mem_peak_mb,
                                    heat: x.worst_heat, note: "\(x.samples ?? 0) holes")
                        }
                    }
                }
                if let holes = d.by_hole?.filter({ ($0.samples ?? 0) > 0 }), !holes.isEmpty {
                    Section("By hole") {
                        ForEach(holes, id: \.self) { h in
                            perfRow("Hole \(h.hole)", fps: h.fps_avg, low: h.fps_low, mem: h.mem_mb, peak: nil, heat: nil,
                                    note: h.gps_acc_m.map { String(format: "GPS ±%.0f m", $0) } ?? "")
                        }
                    }
                }
                if user == nil, let vs = d.by_app_version, !vs.isEmpty {
                    Section("By app version") {
                        ForEach(vs, id: \.self) { v in
                            HStack {
                                Text(v.app_version ?? "unknown")
                                Spacer()
                                fpsText(v.fps_avg)
                                Text("\(v.crashes ?? 0) crashes · \(v.freezes ?? 0) freezes").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let ps = d.recent_problems, !ps.isEmpty {
                    Section("Recent crashes and freezes") {
                        ForEach(ps, id: \.self) { p in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(Self.kindName(p.kind)).bold().foregroundStyle(p.kind == "crash" ? MG.red : .orange)
                                    Text(p.name ?? "").foregroundStyle(.secondary)
                                    Spacer()
                                    Text(Self.when(p.at)).font(.caption).foregroundStyle(.secondary)
                                }
                                Text([Self.phoneName(p.device_model), p.os_version, p.app_version.map { "app \($0)" }].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                                if let x = p.detail { Text(x).font(.caption.monospaced()).lineLimit(4) }
                            }
                        }
                    }
                }
                if user == nil, let us = d.users, !us.isEmpty {
                    Section("Members") {
                        ForEach(us) { u in
                            NavigationLink { AdminPerformanceView(user: u) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(u.name ?? "Member").bold()
                                        Spacer()
                                        fpsText(u.fps_avg)
                                        heatText(u.worst_heat)
                                    }
                                    Text([Self.phoneName(u.device_model), u.os_version, u.mode.map { $0.capitalized }, u.text_size.map { "text \($0)" }]
                                        .compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                if let u = user { person(u) }
            } else if problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(user?.name ?? "Performance")
        .task(id: days) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        #if DEBUG
        if demo { data = Self.sample(days: days, one: user); return }
        #endif
        do { data = try await model.api.adminDiagnostics(days: days, user: user?.user_id); problem = nil }
        catch { problem = (error as? APIError)?.message ?? NetworkProblem(error).message }
    }

    @ViewBuilder private func totals(_ t: AdminDiagnostics.Totals) -> some View {
        Section("Everyone") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                tile("Average", t.fps_avg.map { String(format: "%.0f fps", $0) } ?? "–", Self.fpsColor(t.fps_avg))
                tile("Low (1%)", t.fps_low.map { String(format: "%.0f fps", $0) } ?? "–", Self.fpsColor(t.fps_low))
                tile("Memory", t.mem_mb.map { String(format: "%.0f MB", $0) } ?? "–", .primary)
                tile("Peak", t.mem_peak_mb.map { String(format: "%.0f MB", $0) } ?? "–", .primary)
                tile("Time hot", t.hot_share.map { String(format: "%.0f%%", $0 * 100) } ?? "–", (t.hot_share ?? 0) > 0.1 ? .orange : .primary)
                tile("Battery/round", t.battery_per_round.map { String(format: "%.0f%%", $0) } ?? "–", .primary)
                tile("Crashes", "\(t.crashes ?? 0)", (t.crashes ?? 0) > 0 ? MG.red : .primary)
                tile("Freezes", "\(t.freezes ?? 0)", (t.freezes ?? 0) > 0 ? .orange : .primary)
                tile("Rounds", "\(t.rounds ?? 0)", .primary)
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder private func person(_ u: AdminDiagnostics.Person) -> some View {
        Section("Phone") {
            row("Model", Self.phoneName(u.device_model))
            row("iOS", u.os_version ?? "–")
            row("App", u.app_version ?? "–")
            row("Mode", u.mode?.capitalized ?? "–")
            row("Text size", u.text_size ?? "–")
            row("Last seen", Self.when(u.last_seen))
        }
        Section("Rounds") {
            row("Rounds", "\(u.rounds ?? 0)")
            row("Battery per round", u.battery_per_round.map { String(format: "%.0f%%", $0) } ?? "–")
            row("Rounds in Low Power Mode", "\(u.low_power_rounds ?? 0)")
            row("GPS accuracy", u.gps_acc_m.map { String(format: "±%.0f m", $0) } ?? "–")
            row("Crashes · freezes", "\(u.crashes ?? 0) · \(u.freezes ?? 0)")
        }
    }

    private func tile(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(color).minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.7), lineWidth: 1))
    }

    private func perfRow(_ title: String, fps: Double?, low: Double?, mem: Double?, peak: Double?, heat: String?, note: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).bold()
                Spacer()
                fpsText(fps)
                if let low { Text(String(format: "low %.0f", low)).font(.caption).foregroundStyle(Self.fpsColor(low)) }
                heatText(heat)
            }
            Text([mem.map { String(format: "%.0f MB", $0) }, peak.map { String(format: "peak %.0f MB", $0) }, note.isEmpty ? nil : note]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k); Spacer(); Text(v).foregroundStyle(.secondary) }
    }

    @ViewBuilder private func fpsText(_ f: Double?) -> some View {
        if let f { Text(String(format: "%.0f fps", f)).font(.subheadline.monospacedDigit().bold()).foregroundStyle(Self.fpsColor(f)) }
    }

    @ViewBuilder private func heatText(_ h: String?) -> some View {
        if let h, h == "serious" || h == "critical" {
            Image(systemName: "thermometer.high").foregroundStyle(h == "critical" ? MG.red : .orange)
        }
    }

    static func fpsColor(_ f: Double?) -> Color {
        guard let f else { return .secondary }
        return f >= 55 ? .green : f >= 40 ? .yellow : MG.red
    }

    static func kindName(_ k: String) -> String {
        ["crash": "Crash", "hang": "Freeze", "cpu": "Heavy CPU", "disk": "Heavy disk writes"][k] ?? k
    }

    static func when(_ iso: String?) -> String {
        guard let iso else { return "–" }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
            ?? { let g = DateFormatter(); g.dateFormat = "yyyy-MM-dd HH:mm:ss"; g.timeZone = .gmt; return g.date(from: iso) }()
        guard let d else { return iso }
        return d.formatted(.relative(presentation: .named))
    }

    /// Model ids to names for the phones people have (anything else shows its id).
    static func phoneName(_ id: String?) -> String {
        guard let id else { return "Unknown phone" }
        let names = [
            "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE (2nd)",
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone14,6": "iPhone SE (3rd)", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus", "iPhone15,2": "iPhone 14 Pro",
            "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus", "iPhone16,1": "iPhone 15 Pro",
            "iPhone16,2": "iPhone 15 Pro Max", "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16",
            "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e", "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max",
            "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone Air", "arm64": "Simulator", "x86_64": "Simulator",
        ]
        return names[id] ?? id
    }

    #if DEBUG
    static func sample(days: Int, one: AdminDiagnostics.Person?) -> AdminDiagnostics {
        let json = """
        {"days":\(days),"totals":{"samples":412,"fps_avg":56.8,"fps_low":38.5,"frame_ms_p95":21.4,"mem_mb":318,"mem_peak_mb":402,"hot_share":0.04,
          "worst_heat":"serious","rounds":23,"battery_per_round":14.5,"crashes":1,"freezes":3,"low_power_rounds":2},
         "by_device":[{"device_model":"iPhone14,3","samples":160,"fps_avg":58.9,"fps_low":44.0,"mem_mb":322,"mem_peak_mb":398,"hot_share":0.02,"worst_heat":"fair"},
           {"device_model":"iPhone16,2","samples":120,"fps_avg":59.6,"fps_low":52.1,"mem_mb":330,"mem_peak_mb":402,"hot_share":0,"worst_heat":"nominal"},
           {"device_model":"iPhone12,1","samples":80,"fps_avg":47.2,"fps_low":31.0,"mem_mb":296,"mem_peak_mb":361,"hot_share":0.12,"worst_heat":"serious"},
           {"device_model":"iPhone14,6","samples":52,"fps_avg":38.4,"fps_low":24.5,"mem_mb":281,"mem_peak_mb":344,"hot_share":0.2,"worst_heat":"serious"}],
         "by_hole":[{"hole":1,"samples":30,"fps_avg":55.1,"fps_low":36.2,"mem_mb":326,"gps_acc_m":4.2},{"hole":2,"samples":28,"fps_avg":58.3,"fps_low":41.0,"mem_mb":301,"gps_acc_m":3.8},
           {"hole":3,"samples":27,"fps_avg":57.9,"fps_low":40.2,"mem_mb":305,"gps_acc_m":5.1},{"hole":4,"samples":25,"fps_avg":53.0,"fps_low":34.9,"mem_mb":334,"gps_acc_m":6.4}],
         "by_app_version":[{"app_version":"1.0 (202612132042)","samples":210,"fps_avg":57.4,"crashes":0,"freezes":1},{"app_version":"1.0 (202612131903)","samples":202,"fps_avg":56.1,"crashes":1,"freezes":2}],
         "recent_problems":[{"kind":"hang","name":"Pat","device_model":"iPhone14,6","os_version":"iOS 26.1","app_version":"1.0 (202612131903)","detail":"froze for 2.4 s","at":"2026-12-13T18:02:11Z"},
           {"kind":"crash","name":"Sam","device_model":"iPhone12,1","os_version":"iOS 26.0","app_version":"1.0 (202612131903)","detail":"exception 1 · signal 9 · Namespace JETSAM","at":"2026-12-12T15:40:02Z"}],
         "users":[{"user_id":"u1","name":"Pat","device_model":"iPhone14,6","os_version":"iOS 26.1","app_version":"1.0 (202612132042)","mode":"simple","text_size":"XL","fps_avg":38.4,"worst_heat":"serious","rounds":6,"battery_per_round":19,"gps_acc_m":5.2,"low_power_rounds":2,"crashes":0,"freezes":2,"last_seen":"2026-12-13T18:30:00Z"},
           {"user_id":"u2","name":"Sam","device_model":"iPhone12,1","os_version":"iOS 26.0","app_version":"1.0 (202612131903)","mode":"pro","text_size":"L (default)","fps_avg":47.2,"worst_heat":"serious","rounds":4,"battery_per_round":16,"gps_acc_m":4.1,"crashes":1,"freezes":1,"last_seen":"2026-12-12T16:00:00Z"},
           {"user_id":"u3","name":"Lee","device_model":"iPhone16,2","os_version":"iOS 26.1","app_version":"1.0 (202612132042)","mode":"pro","text_size":"L (default)","fps_avg":59.6,"worst_heat":"nominal","rounds":13,"battery_per_round":11,"gps_acc_m":3.6,"crashes":0,"freezes":0,"last_seen":"2026-12-13T19:10:00Z"}]}
        """
        var d = (try? JSONDecoder().decode(AdminDiagnostics.self, from: Data(json.utf8))) ?? AdminDiagnostics()
        if let one {
            d.by_device = nil; d.users = [one]
            d.recent_problems = d.recent_problems?.filter { $0.name == one.name }
        }
        return d
    }
    #endif
}
