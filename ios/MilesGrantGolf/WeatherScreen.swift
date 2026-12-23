import SwiftUI
import MapKit
import CoreImage
import MGGKit

/// The Weather tab (owner, 2026-12-12): a TV-weather look that is graphical, colourful and easy to read. Now (temperature
/// and feels-like in colour, a wind dial that turns with the phone, gusts), when rain arrives, an animated radar loop
/// around the course with lightning strikes, the hour-by-hour forecast, and when it last rained with 24 h / 7 day totals.
struct WeatherScreen: View {
    @Environment(AppModel.self) private var model
    @State private var compass = Compass()
    @State private var history: RainHistory?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("Weather at the course").font(MG.title(26)).foregroundStyle(MG.cream).padding(.top, 8)
                if let w = model.weather {
                    nowCard(w)
                    // Last rain and rain totals right under the temperature and compass (owner, change list 12).
                    historyCard
                    rainCard(w)
                    RadarPanel(height: 360)
                    hourly(w)
                } else {
                    ProgressView("Getting the weather…").tint(MG.gold).foregroundStyle(MG.mist).padding(40)
                    historyCard
                    RadarPanel(height: 360)
                }
                Text("Forecast: Open-Meteo. Radar: RainViewer. Lightning: Blitzortung community network.")
                    .font(.system(size: 11)).foregroundStyle(MG.muted).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 14).padding(.bottom, 24)
        }
        .background(GrassBackground(scrim: 0.62).ignoresSafeArea())
        .onAppear { compass.start() }
        .onDisappear { compass.stop() }
        .task { history = try? await RainHistory.fetch() }
    }

    // MARK: Now

    private func nowCard(_ w: CourseWeather) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: CourseWeather.icon(code: w.code, day: w.isDay)).symbolRenderingMode(.multicolor).font(.system(size: 34))
                    Text(CourseWeather.words(code: w.code)).font(.system(size: 18, weight: .heavy)).foregroundStyle(MG.cream)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                Text("\(w.tempF)°").font(.system(size: 72, weight: .black, design: .rounded)).foregroundStyle(TempButton.color(w.tempF))
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 2)
                if let f = w.feelsLikeF {
                    Text("Feels like \(f)°").font(.system(size: 17, weight: .heavy)).foregroundStyle(TempButton.color(f))
                }
                if (w.feelsLikeF ?? w.tempF) >= 90 {
                    Label("Stay hydrated", systemImage: "drop.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(MG.red)
                }
            }
            Spacer(minLength: 0)
            WindDial(mph: w.windMph, gust: w.gustMph, from: w.windFrom, heading: compass.heading)
                .frame(width: 150, height: 150)
        }
        .padding(16)
        .mgPanel(radius: 20, border: MG.gold)
    }

    private func rainCard(_ w: CourseWeather) -> some View {
        let (title, color): (String, Color) = switch w.rainMinutes {
        case nil: ("No rain expected in the next 48 hours", MG.player)
        case 0?: ("Raining now", MG.blue)
        case let m? where m < 60: ("Rain in about \(m) minutes", MG.amber)
        case let m?: ("Rain likely " + Self.when(Date().addingTimeInterval(Double(m) * 60)), MG.mist)
        }
        return HStack(spacing: 12) {
            Image(systemName: w.rainMinutes == nil ? "sun.max.fill" : "cloud.rain.fill").symbolRenderingMode(.multicolor).font(.system(size: 28))
            VStack(alignment: .leading, spacing: 2) {
                MGLabel(text: "Rain", color: MG.gold)
                Text(title).font(.system(size: 17, weight: .heavy)).foregroundStyle(color)
            }
            Spacer(minLength: 0)
            if let a = model.lightningAlert {
                VStack(spacing: 0) {
                    Text("⚡").font(.system(size: 22))
                    Text("\(Int(a.miles)) mi \(a.direction)").font(.system(size: 12, weight: .heavy)).foregroundStyle(.black)
                }
                .padding(6).background(MG.amber, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
        .mgPanel(radius: 16)
    }

    // MARK: Hourly

    private func hourly(_ w: CourseWeather) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            MGLabel(text: "Next 12 hours", color: MG.gold, size: 13)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(w.nextHours(12)) { h in
                        VStack(spacing: 6) {
                            Text(h.label).font(.system(size: 13, weight: .heavy)).foregroundStyle(MG.cream)
                            Image(systemName: CourseWeather.icon(code: h.code, day: h.isDay)).symbolRenderingMode(.multicolor)
                                .font(.system(size: 22)).frame(height: 26)
                            Text("\(h.tempF)°").font(.system(size: 20, weight: .black, design: .rounded)).foregroundStyle(TempButton.color(h.tempF))
                            // Rain chance as a little bar.
                            ZStack(alignment: .bottom) {
                                Capsule().fill(.white.opacity(0.12)).frame(width: 10, height: 40)
                                Capsule().fill(MG.blue).frame(width: 10, height: max(3, 40 * Double(h.rainChance) / 100))
                            }
                            Text("\(h.rainChance)%").font(.system(size: 12, weight: .bold)).foregroundStyle(h.rainChance >= 40 ? MG.blue : MG.mist)
                            HStack(spacing: 2) {
                                Image(systemName: "location.north.fill").font(.system(size: 9)).rotationEffect(.degrees(h.windFrom + 180))
                                Text("\(h.windMph)").font(.system(size: 12, weight: .bold))
                            }
                            .foregroundStyle(MG.mist)
                        }
                        .frame(width: 58).padding(.vertical, 10)
                        .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(h.label): \(h.tempF) degrees, \(h.rainChance) percent chance of rain, wind \(h.windMph) miles per hour")
                    }
                }
            }
        }
        .padding(14)
        .mgPanel(radius: 16)
    }

    // MARK: Rain history

    @ViewBuilder private var historyCard: some View {
        if let h = history {
            HStack(spacing: 10) {
                stat("Last rain", h.lastRain.map { Self.ago($0) } ?? "Over a week ago", icon: "clock.arrow.circlepath")
                stat("Last 24 h", String(format: "%.2f in", h.last24), icon: "drop.fill")
                stat("Last 7 days", String(format: "%.2f in", h.last7), icon: "drop.triangle.fill")
            }
        }
    }

    private func stat(_ t: String, _ v: String, icon: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(MG.blue)
            Text(v).font(.system(size: 17, weight: .heavy, design: .rounded)).foregroundStyle(MG.cream).lineLimit(1).minimumScaleFactor(0.6)
            MGLabel(text: t, size: 10)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .mgPanel(radius: 14)
        .accessibilityElement(children: .combine)
    }

    /// "around 2 PM" today, "tomorrow around 9 AM".
    static func when(_ d: Date) -> String {
        let hour = d.formatted(.dateTime.hour())
        return Calendar.current.isDateInToday(d) ? "around \(hour)" : Calendar.current.isDateInTomorrow(d) ? "tomorrow around \(hour)"
            : d.formatted(.dateTime.weekday(.wide)) + " around \(hour)"
    }

    static func ago(_ d: Date, now: Date = .now) -> String {
        let h = Int(now.timeIntervalSince(d) / 3600)
        if h < 1 { return "Within the hour" }
        if h < 24 { return "\(h) h ago" }
        let days = h / 24
        return days == 1 ? "Yesterday" : "\(days) days ago"
    }
}

/// A compass dial that turns with the phone: N/E/S/W stay true to the world, the blue arrow shows where the wind
/// blows toward, the middle shows the speed and gusts.
struct WindDial: View {
    let mph: Int
    let gust: Int?
    let from: Double
    let heading: Double?

    var body: some View {
        let turn = -(heading ?? 0)
        ZStack {
            Circle().fill(.black.opacity(0.35))
            Circle().stroke(MG.gold.opacity(0.7), lineWidth: 2)
            ForEach(0..<36, id: \.self) { i in
                Rectangle().fill(i % 9 == 0 ? MG.gold : MG.mist.opacity(0.5))
                    .frame(width: i % 9 == 0 ? 2.5 : 1, height: i % 9 == 0 ? 10 : 5)
                    .offset(y: -66)
                    .rotationEffect(.degrees(Double(i) * 10))
            }
            ForEach(Array(["N", "E", "S", "W"].enumerated()), id: \.offset) { i, s in
                Text(s).font(.system(size: 13, weight: .black)).foregroundStyle(s == "N" ? MG.red : MG.cream)
                    .rotationEffect(.degrees(-turn - Double(i) * 90))
                    .offset(y: -50)
                    .rotationEffect(.degrees(Double(i) * 90))
            }
            // Arrow across the dial: tail where the wind comes from, head where it blows to.
            WindArrowShape().fill(MG.blue)
                .frame(width: 26, height: 112)
                .shadow(color: .black.opacity(0.5), radius: 2)
                .rotationEffect(.degrees(from + 180))
            VStack(spacing: -2) {
                Text("\(mph)").font(.system(size: 30, weight: .black, design: .rounded)).foregroundStyle(.white)
                Text("mph").font(.system(size: 11, weight: .bold)).foregroundStyle(MG.mist)
                if let g = gust, g > mph { Text("gusts \(g)").font(.system(size: 11, weight: .heavy)).foregroundStyle(MG.amber) }
            }
            .frame(width: 62, height: 62)
            .background(Circle().fill(MG.deep.opacity(0.92)))
            .rotationEffect(.degrees(-turn))
        }
        .rotationEffect(.degrees(turn))
        .animation(.easeOut(duration: 0.3), value: heading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wind \(mph) miles per hour from \(LightningRule.cardinal(from))" + (gust.map { ", gusts \($0)" } ?? ""))
    }
}

/// Pointing up: a head at the top, a thin shaft, a notched tail at the bottom.
struct WindArrowShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height, shaft = w * 0.26
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + w * 0.95))
        p.addLine(to: CGPoint(x: r.midX + shaft / 2, y: r.minY + w * 0.8))
        p.addLine(to: CGPoint(x: r.midX + shaft / 2, y: r.maxY - w * 0.35))
        p.addLine(to: CGPoint(x: r.midX + w * 0.4, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY - w * 0.25))
        p.addLine(to: CGPoint(x: r.midX - w * 0.4, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX - shaft / 2, y: r.maxY - w * 0.35))
        p.addLine(to: CGPoint(x: r.midX - shaft / 2, y: r.minY + w * 0.8))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + w * 0.95))
        p.closeSubpath()
        _ = h
        return p
    }
}

/// Rain over the past week at the course, from Open-Meteo's hourly precipitation (`past_days=7`).
struct RainHistory: Sendable {
    var lastRain: Date?
    var last24: Double
    var last7: Double

    static func fetch(now: Date = .now) async throws -> RainHistory {
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=27.147&longitude=-80.179&hourly=precipitation"
            + "&past_days=7&forecast_days=1&precipitation_unit=inch&timezone=America%2FNew_York")!
        struct Raw: Decodable { struct H: Decodable { var time: [String]; var precipitation: [Double?] }; var hourly: H }
        let (data, _) = try await URLSession.shared.data(from: url)
        let r = try JSONDecoder().decode(Raw.self, from: data)
        var last: Date?, d1 = 0.0, d7 = 0.0
        for (i, s) in r.hourly.time.enumerated() {
            guard let t = CourseWeather.parse(s), t <= now else { continue }
            let p = r.hourly.precipitation[i] ?? 0
            if now.timeIntervalSince(t) <= 24 * 3600 { d1 += p }
            if now.timeIntervalSince(t) <= 7 * 24 * 3600 { d7 += p }
            if p >= 0.01 { last = t }
        }
        return RainHistory(lastRain: last, last24: d1, last7: d7)
    }
}

// MARK: Radar

/// Animated rain radar about 35 miles around the course: RainViewer's recent frames over a map, the course marked,
/// and lightning strikes from the last 30 minutes (newer = brighter). Used on the Weather tab and from Play's Radar button.
struct RadarPanel: View {
    @Environment(AppModel.self) private var model
    var height: CGFloat = 360
    @State private var loop = RadarLoop()
    @State private var index = 0
    @State private var playing = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                MGLabel(text: "Radar · last hour", color: MG.gold, size: 13)
                Spacer()
                if let f = loop.frames[safe: index] {
                    Text(f.time.formatted(date: .omitted, time: .shortened)).font(.system(size: 13, weight: .heavy)).monospacedDigit()
                        .foregroundStyle(index == loop.frames.count - 1 ? MG.player : MG.cream)
                }
                Button { playing.toggle() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(MG.cream)
                        .frame(width: 32, height: 28).background(.black.opacity(0.35), in: Capsule())
                }
                .accessibilityLabel(playing ? "Pause radar" : "Play radar")
            }
            GeometryReader { geo in
                ZStack {
                    if let base = loop.base {
                        Image(uiImage: base).resizable().scaledToFill()
                    } else {
                        Color.black.opacity(0.4)
                    }
                    // Each frame already has the map drawn under the rain (owner, 2026-12-13: the map went black
                    // behind the rain on the phone), so it never depends on see-through pixels.
                    if let img = loop.frames[safe: index]?.image {
                        Image(uiImage: img).resizable().interpolation(.high).scaledToFill()
                    }
                    if let marks = loop.marks { Image(uiImage: marks).resizable().scaledToFill() }
                    if loop.base == nil || loop.frames.isEmpty {
                        VStack(spacing: 6) {
                            if loop.failed { Text("Radar isn't available right now").foregroundStyle(MG.mist) }
                            else { ProgressView().tint(MG.gold); Text("Loading radar…").font(.footnote).foregroundStyle(MG.mist) }
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .task(id: "\(Int(geo.size.width))x\(Int(geo.size.height))") { await loop.load(size: geo.size, strikes: try? await model.api.lightning().strikes) }
            }
            .frame(height: height)
            // Timeline dots.
            HStack(spacing: 4) {
                ForEach(loop.frames.indices, id: \.self) { i in
                    Capsule().fill(i == index ? MG.gold : .white.opacity(0.25)).frame(height: 5)
                }
            }
            HStack(spacing: 12) {
                legend(MG.player, "Light"); legend(MG.amber, "Moderate"); legend(MG.red, "Heavy")
                Spacer()
                Label("Lightning", systemImage: "bolt.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(MG.amber)
            }
        }
        .padding(14)
        .mgPanel(radius: 16)
        .task(id: playing) {
            while playing && !Task.isCancelled {
                let last = index >= loop.frames.count - 1
                try? await Task.sleep(for: .milliseconds(last ? 1600 : 450))
                guard !loop.frames.isEmpty else { continue }
                index = (index + 1) % loop.frames.count
            }
        }
        .onChange(of: loop.frames.count) { _, n in index = max(0, n - 1) }
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) { Circle().fill(c).frame(width: 8, height: 8); Text(t).font(.system(size: 11, weight: .bold)).foregroundStyle(MG.mist) }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

@MainActor @Observable
final class RadarLoop {
    struct Frame { var time: Date; var image: UIImage }
    private(set) var frames: [Frame] = []
    private(set) var base: UIImage?
    private(set) var marks: UIImage?
    private(set) var failed = false
    private var loadedSize: CGSize = .zero
    /// Bumped on every load so a slower, older load (e.g. one started mid sheet animation) can't overwrite a newer one.
    private var generation = 0

    /// About 35 miles each way from the course.
    static let radiusMiles = 35.0
    /// RainViewer's free tiles stop at zoom 7.
    private static let zoom = 7

    func load(size: CGSize, strikes: [Strike]?) async {
        // Play's Radar opens in a sheet, whose size changes while it slides up. Loading at a half-laid-out size (and
        // only re-keying on width) drew the map off-centre, over Lake Okeechobee (owner, 2026-12-13). Wait for a real
        // size, reload when either side changes, and drop results from older loads.
        guard size.width > 100, size.height > 100,
              abs(size.width - loadedSize.width) > 1 || abs(size.height - loadedSize.height) > 1 else { return }
        loadedSize = size
        generation += 1
        let gen = generation
        frames = []; base = nil; marks = nil; failed = false
        let c = Course.center
        // Same shape as the panel so nothing is stretched; the shorter side covers the radius.
        let aspect = Double(size.width / size.height)
        let halfLatMi = aspect >= 1 ? Self.radiusMiles : Self.radiusMiles / aspect
        let halfLngMi = aspect >= 1 ? Self.radiusMiles * aspect : Self.radiusMiles
        let dLat = halfLatMi / 69.0
        let dLng = halfLngMi / (69.0 * cos(c.lat * .pi / 180))
        let north = c.lat + dLat, south = c.lat - dLat
        let west = c.lng - dLng, east = c.lng + dLng
        let box = (north: north, south: south, west: west, east: east)

        // Base map.
        let opts = MKMapSnapshotter.Options()
        opts.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: c.lat, longitude: c.lng),
                                         span: MKCoordinateSpan(latitudeDelta: north - south, longitudeDelta: east - west))
        opts.size = size
        // Satellite overview with road names (owner, 2026-12-13: "a satellite overview with the live radar"),
        // toned down a little so the rain colours stand out on it.
        let cfg = MKHybridMapConfiguration(elevationStyle: .flat)
        cfg.pointOfInterestFilter = .excludingAll
        opts.preferredConfiguration = cfg
        guard let snap = try? await MKMapSnapshotter(options: opts).start() else { if gen == generation { failed = true }; return }
        guard gen == generation else { return }
        base = Self.mute(snap.image)

        // Course marker and lightning, drawn where the snapshot puts them.
        marks = UIGraphicsImageRenderer(size: size, format: Self.format(opaque: false)).image { ctx in
            let g = ctx.cgContext
            if let strikes {
                let now = Date()
                for s in strikes {
                    let p = snap.point(for: Self.destination(from: c, miles: s.mi, bearing: s.brg))
                    let age = now.timeIntervalSince(s.date) / 60
                    let a = CGFloat(max(0.35, 1 - age / 30))
                    let cfg = UIImage.SymbolConfiguration(pointSize: 14, weight: .black)
                    UIImage(systemName: "bolt.fill", withConfiguration: cfg)?
                        .withTintColor(UIColor(red: 1, green: 0.85, blue: 0.2, alpha: a), renderingMode: .alwaysOriginal)
                        .draw(at: CGPoint(x: p.x - 6, y: p.y - 9))
                }
            }
            let p = snap.point(for: CLLocationCoordinate2D(latitude: c.lat, longitude: c.lng))
            g.setFillColor(UIColor(red: 0.83, green: 0.69, blue: 0.22, alpha: 1).cgColor)
            g.setStrokeColor(UIColor.white.cgColor)
            g.setLineWidth(2)
            g.fillEllipse(in: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14))
            g.strokeEllipse(in: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14))
            let label = "MG GOLF" as NSString
            label.draw(at: CGPoint(x: p.x + 10, y: p.y - 9), withAttributes: [
                .font: UIFont.systemFont(ofSize: 13, weight: .heavy), .foregroundColor: UIColor.white,
                .strokeColor: UIColor.black, .strokeWidth: -3])
            // 10-mile ring.
            let ring = snap.point(for: Self.destination(from: c, miles: 10, bearing: 0))
            let r = abs(p.y - ring.y)
            g.setStrokeColor(UIColor.white.withAlphaComponent(0.35).cgColor)
            g.setLineWidth(1)
            g.setLineDash(phase: 0, lengths: [4, 4])
            g.strokeEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        }

        // Radar frames: the last hour (RainViewer keeps 10-minute frames for about two hours).
        guard let list = try? await RadarFrame.recent() else { if gen == generation { failed = true }; return }
        guard gen == generation else { return }
        let nw = snap.point(for: CLLocationCoordinate2D(latitude: box.north, longitude: box.west))
        let se = snap.point(for: CLLocationCoordinate2D(latitude: box.south, longitude: box.east))
        var out: [Frame] = []
        for f in list.suffix(7) {
            if let img = await Self.composite(frame: f, box: box, into: size, nw: nw, se: se, over: base) {
                guard gen == generation else { return }
                out.append(Frame(time: f.time, image: img))
                frames = out
            }
        }
        if out.isEmpty, gen == generation { failed = true }
    }

    /// Standard-range drawing. The default picks extended range on the phone's HDR screen, where the see-through
    /// radar frames showed black instead of the map (the Simulator has no HDR screen, so it looked fine there).
    static func format(opaque: Bool) -> UIGraphicsImageRendererFormat {
        let f = UIGraphicsImageRendererFormat()
        f.preferredRange = .standard
        f.opaque = opaque
        return f
    }

    /// Grey, slightly dark version of the map so radar colours stand out (MapKit's own muted style still tints land).
    /// Softer satellite: less colour and a little darker, so green/yellow/red rain reads clearly on top.
    static func mute(_ img: UIImage) -> UIImage {
        guard let ci = CIImage(image: img), let f = CIFilter(name: "CIColorControls") else { return img }
        f.setValue(ci, forKey: kCIInputImageKey)
        f.setValue(0.45, forKey: kCIInputSaturationKey)
        f.setValue(-0.06, forKey: kCIInputBrightnessKey)
        f.setValue(0.95, forKey: kCIInputContrastKey)
        guard let out = f.outputImage, let cg = CIContext().createCGImage(out, from: ci.extent) else { return img }
        return UIImage(cgImage: cg, scale: img.scale, orientation: img.imageOrientation)
    }

    static func destination(from c: Coordinate, miles: Double, bearing: Double) -> CLLocationCoordinate2D {
        let r = 3958.8, d = miles / r, b = bearing * .pi / 180
        let la1 = c.lat * .pi / 180, lo1 = c.lng * .pi / 180
        let la2 = asin(sin(la1) * cos(d) + cos(la1) * sin(d) * cos(b))
        let lo2 = lo1 + atan2(sin(b) * sin(d) * cos(la1), cos(d) - sin(la1) * sin(la2))
        return CLLocationCoordinate2D(latitude: la2 * 180 / .pi, longitude: lo2 * 180 / .pi)
    }

    /// Web-Mercator pixel position at a zoom level (256-px world tiles).
    private static func pixel(lat: Double, lng: Double, z: Int) -> CGPoint {
        let n = pow(2.0, Double(z)) * 256
        let x = (lng + 180) / 360 * n
        let s = sin(lat * .pi / 180)
        let y = (0.5 - log((1 + s) / (1 - s)) / (4 * .pi)) * n
        return CGPoint(x: x, y: y)
    }

    /// Fetches the tiles under the box for one frame and draws the box's piece where the snapshot shows it.
    private static func composite(frame: RadarFrame, box: (north: Double, south: Double, west: Double, east: Double),
                                  into size: CGSize, nw: CGPoint, se: CGPoint, over base: UIImage?) async -> UIImage? {
        let z = zoom
        let a = pixel(lat: box.north, lng: box.west, z: z), b = pixel(lat: box.south, lng: box.east, z: z)
        let tx0 = Int(a.x / 256), tx1 = Int(b.x / 256), ty0 = Int(a.y / 256), ty1 = Int(b.y / 256)
        var tiles: [(Int, Int, UIImage)] = []
        await withTaskGroup(of: (Int, Int, UIImage?).self) { group in
            for tx in tx0...tx1 { for ty in ty0...ty1 {
                group.addTask {
                    // 512-px tiles at zoom 7 are RainViewer's sharpest free option.
                    let url = URL(string: "\(frame.host)\(frame.path)/512/\(z)/\(tx)/\(ty)/2/1_1.png")!
                    guard let (data, resp) = try? await URLSession.shared.data(from: url),
                          (resp as? HTTPURLResponse)?.statusCode == 200 else { return (tx, ty, nil) }
                    return (tx, ty, UIImage(data: data))
                }
            } }
            for await (x, y, img) in group { if let img { tiles.append((x, y, img)) } }
        }
        guard !tiles.isEmpty else { return nil }
        // Scale: snapshot points per mercator pixel.
        let sx = (se.x - nw.x) / (b.x - a.x), sy = (se.y - nw.y) / (b.y - a.y)
        return UIGraphicsImageRenderer(size: size, format: format(opaque: base != nil)).image { ctx in
            ctx.cgContext.interpolationQuality = .high
            // The map first, then the rain over it at 85 %.
            base?.draw(in: CGRect(origin: .zero, size: size))
            for (tx, ty, img) in tiles {
                let ox = (Double(tx) * 256 - a.x) * sx + nw.x
                let oy = (Double(ty) * 256 - a.y) * sy + nw.y
                img.draw(in: CGRect(x: ox, y: oy, width: 256 * sx, height: 256 * sy), blendMode: .normal, alpha: base == nil ? 1 : 0.85)
            }
        }
    }
}

extension RadarFrame {
    /// Every past frame RainViewer offers (about two hours, every 10 minutes), oldest first, plus any nowcast.
    static func recent(session: URLSession = .shared) async throws -> [RadarFrame] {
        struct Raw: Decodable {
            struct Frame: Decodable { var time: Double; var path: String }
            struct Radar: Decodable { var past: [Frame]; var nowcast: [Frame]? }
            var host: String
            var radar: Radar
        }
        let (data, _) = try await session.data(from: URL(string: "https://api.rainviewer.com/public/weather-maps.json")!)
        let r = try JSONDecoder().decode(Raw.self, from: data)
        return (r.radar.past + (r.radar.nowcast ?? [])).map { RadarFrame(host: r.host, path: $0.path, time: Date(timeIntervalSince1970: $0.time)) }
    }
}

/// Play's Radar button opens this over the hole.
struct RadarSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView { RadarPanel(height: 460).padding(14) }
                .background(GrassBackground(scrim: 0.62).ignoresSafeArea())
                .navigationTitle("Radar").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.tint(MG.gold) } }
        }
    }
}
