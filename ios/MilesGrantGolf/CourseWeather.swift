import Foundation
import MGGKit

/// Temperature, rain timing and the hour-by-hour forecast at the course, from Open-Meteo (free, no key).
/// The website gets "minutes until rain" from Tomorrow.io with a key; the app uses Open-Meteo's 15-minute
/// precipitation instead, so it needs no key and is finer-grained.
struct CourseWeather: Equatable, Sendable {
    struct Hour: Equatable, Sendable, Identifiable {
        var time: Date
        var label: String          // "3 PM"
        var tempF: Int
        var rainChance: Int        // %
        var rainInches: Double
        var code: Int
        var isDay: Bool
        var windMph: Int
        var gustMph: Int
        var windFrom: Double
        var id: Date { time }
    }

    var tempF: Int
    var feelsLikeF: Int?
    var code: Int
    var isDay: Bool
    var windMph: Int
    var gustMph: Int?
    var windFrom: Double
    /// 0 = raining now, n = rain expected in n minutes, nil = none in the next 48 hours.
    var rainMinutes: Int?
    var hours: [Hour]
    var fetchedAt: Date

    static let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=27.147&longitude=-80.179"
        + "&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m,precipitation,is_day"
        + "&minutely_15=precipitation&forecast_minutely_15=24"
        + "&hourly=temperature_2m,precipitation_probability,precipitation,weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m,is_day"
        + "&temperature_unit=fahrenheit&wind_speed_unit=mph&precipitation_unit=inch&timezone=America%2FNew_York&forecast_hours=48")!

    static func fetch(session: URLSession = .shared) async throws -> CourseWeather {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw URLError(.badServerResponse) }
        return try decode(data, now: .now)
    }

    private struct Raw: Decodable {
        struct Current: Decodable {
            var time: String
            var temperature_2m: Double
            var apparent_temperature: Double?
            var weather_code: Int?
            var wind_speed_10m: Double?
            var wind_direction_10m: Double?
            var wind_gusts_10m: Double?
            var precipitation: Double?
            var is_day: Int?
        }
        struct Minutely: Decodable { var time: [String]; var precipitation: [Double?] }
        struct Hourly: Decodable {
            var time: [String]
            var temperature_2m: [Double?]
            var precipitation_probability: [Int?]
            var precipitation: [Double?]
            var weather_code: [Int?]
            var wind_speed_10m: [Double?]
            var wind_direction_10m: [Double?]
            var wind_gusts_10m: [Double?]
            var is_day: [Int?]
        }
        var current: Current
        var minutely_15: Minutely?
        var hourly: Hourly
    }

    /// Open-Meteo local times look like "2026-12-10T15:00" (course time zone, no offset).
    static func parse(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return f.date(from: s)
    }

    static func hourLabel(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "h a"
        return f.string(from: d)
    }

    static func decode(_ data: Data, now: Date) throws -> CourseWeather {
        let r = try JSONDecoder().decode(Raw.self, from: data)
        let c = r.current
        var hours: [Hour] = []
        let h = r.hourly
        for i in h.time.indices {
            guard let t = parse(h.time[i]) else { continue }
            hours.append(Hour(time: t, label: hourLabel(t), tempF: Int((h.temperature_2m[i] ?? 0).rounded()),
                              rainChance: h.precipitation_probability[i] ?? 0, rainInches: h.precipitation[i] ?? 0,
                              code: h.weather_code[i] ?? 3, isDay: (h.is_day[i] ?? 1) == 1,
                              windMph: Int((h.wind_speed_10m[i] ?? 0).rounded()), gustMph: Int((h.wind_gusts_10m[i] ?? 0).rounded()),
                              windFrom: h.wind_direction_10m[i] ?? 0))
        }
        // Rain timing: raining now, then the 15-minute steps (next 6 hours), then the hourly chance (to 48 hours),
        // the same 40% rule the website uses.
        var rain: Int?
        if (c.precipitation ?? 0) > 0.001 { rain = 0 }
        if rain == nil, let m = r.minutely_15 {
            for (i, s) in m.time.enumerated() {
                guard let t = parse(s), t.addingTimeInterval(15 * 60) > now, (m.precipitation[i] ?? 0) > 0.002 else { continue }
                rain = max(0, Int(t.timeIntervalSince(now) / 60))
                break
            }
        }
        if rain == nil {
            for hr in hours where hr.time.addingTimeInterval(3600) > now && (hr.rainChance >= 40 || hr.rainInches > 0.01) {
                rain = max(0, Int(hr.time.timeIntervalSince(now) / 60))
                break
            }
        }
        return CourseWeather(tempF: Int(c.temperature_2m.rounded()), feelsLikeF: c.apparent_temperature.map { Int($0.rounded()) },
                             code: c.weather_code ?? 3, isDay: (c.is_day ?? 1) == 1, windMph: Int((c.wind_speed_10m ?? 0).rounded()),
                             gustMph: c.wind_gusts_10m.map { Int($0.rounded()) }, windFrom: c.wind_direction_10m ?? 0,
                             rainMinutes: rain, hours: hours, fetchedAt: now)
    }

    /// The next six whole hours after now (the website's forecast panel).
    func nextHours(_ n: Int = 6, now: Date = .now) -> [Hour] {
        Array(hours.filter { $0.time > now }.prefix(n))
    }

    static func icon(code: Int, day: Bool) -> String {
        if code == 0 { return day ? "sun.max.fill" : "moon.stars.fill" }
        if code <= 2 { return day ? "cloud.sun.fill" : "cloud.moon.fill" }
        if code == 3 { return "cloud.fill" }
        if code == 45 || code == 48 { return "cloud.fog.fill" }
        if code >= 95 { return "cloud.bolt.rain.fill" }
        if code >= 80 { return "cloud.sun.rain.fill" }
        if code >= 61 { return "cloud.rain.fill" }
        if code >= 51 { return "cloud.drizzle.fill" }
        return "cloud.fill"
    }

    static func words(code: Int) -> String {
        code == 0 ? "Clear" : code <= 2 ? "Partly cloudy" : code == 3 ? "Cloudy" : code == 45 || code == 48 ? "Fog"
            : code >= 95 ? "Thunderstorms" : code >= 80 ? "Showers" : code >= 61 ? "Rain" : code >= 51 ? "Drizzle" : "Cloudy"
    }
}

/// Latest rain-radar frame from RainViewer (free, no key), drawn over the hole map like the website's Radar button.
struct RadarFrame: Equatable, Sendable {
    var host: String
    var path: String
    var time: Date

    /// Tile URL template for MapKit (`{z}/{x}/{y}`), colour scheme 2, smoothed, with snow.
    var template: String { "\(host)\(path)/256/{z}/{x}/{y}/2/1_1.png" }

    static func latest(session: URLSession = .shared) async throws -> RadarFrame {
        struct Raw: Decodable {
            struct Frame: Decodable { var time: Double; var path: String }
            struct Radar: Decodable { var past: [Frame]; var nowcast: [Frame]? }
            var host: String
            var radar: Radar
        }
        let (data, _) = try await session.data(from: URL(string: "https://api.rainviewer.com/public/weather-maps.json")!)
        let r = try JSONDecoder().decode(Raw.self, from: data)
        guard let f = r.radar.past.last else { throw URLError(.cannotParseResponse) }
        return RadarFrame(host: r.host, path: f.path, time: Date(timeIntervalSince1970: f.time))
    }
}
