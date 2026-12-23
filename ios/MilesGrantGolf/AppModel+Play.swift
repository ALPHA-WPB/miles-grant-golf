import Foundation
import AVFoundation
import UIKit
import MGGKit

/// A shot measured on the phone: "Tap before swing" where it was hit, "Tap at ball" where it ended up.
struct PhoneShot: Codable, Hashable, Sendable {
    var from: Coordinate
    var to: Coordinate
    var yards: Int
    var time: Date = .now
    /// The club, when club tracking is on and one was picked.
    var club: Club?
}

/// The big card shown after a shot ("Shot 2 · 187 yds · 143 to the pin").
struct ShotFlashInfo: Equatable, Identifiable {
    var shotNumber: Int
    var yards: Int
    /// Nil when you're not on the course (no "36,731 yards to the pin").
    var toPin: Int?
    /// At most one bit of praise: "Longest shot today!" or "Your 3rd longest ever".
    var callout: String?
    var id = UUID()
}

/// Everything the website's Play screen does, on the app model: phone shot measuring, holing out and picking up,
/// moving between holes (with the automatic "Moving to Hole N?" prompt), the start screen's nearest hole,
/// weather and the admin pin check. Rules and numbers match `src/App.jsx`.
extension AppModel {
    /// A usable GPS fix: on or near the course and not too rough (Precise Location off gives km-wide fixes).
    var gps: Coordinate? {
        guard let c = location.coordinate, (location.accuracyMeters ?? 999) <= 150 else { return nil }
        return c
    }

    /// Holes this round covers (front nine, back nine or all 18), for the arrows and the hole picker.
    var roundHoles: ClosedRange<Int> {
        switch roundType {
        case .front9: 1...9
        case .back9: 10...18
        default: 1...18
        }
    }

    /// Scoring is on ("Keep score" pressed or a round started).
    var scoring: Bool { playing }

    // MARK: Yardages

    // Owner, 2026-12-13: always show the distance, on the course or not (yards under a mile, miles over; see Dist).
    var yardsToPin: Int? { gps.map { Int(Geo.yards($0, hole.green).rounded()) } }
    var yardsToFront: Int? { gps.map { Int(Geo.yards($0, hole.greenFront).rounded()) } }
    var yardsToBack: Int? { gps.map { Int(Geo.yards($0, hole.greenBack).rounded()) } }

    /// "set today", "set yesterday", "set 3 days ago" (website `pinAge`).
    var pinAge: String? {
        guard let s = hole.pinSetAt else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let d = iso.date(from: s) ?? ISO8601DateFormatter().date(from: s) else { return nil }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "set today" }
        let days = max(1, cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: .now)).day ?? 1)
        return days == 1 ? "set yesterday" : "set \(days) days ago"
    }

    // MARK: Shots

    var holeShots: [PhoneShot] { phoneShots[currentHole] ?? [] }

    /// Shots for the scorecard and summary: the phone's own if any, otherwise the Watch's.
    var roundShots: [Int: [TrackedShot]] {
        var all = shots
        for (h, list) in phoneShots where !list.isEmpty {
            all[h] = list.map { TrackedShot(hole: h, time: $0.time, location: $0.from, source: .manual, kind: .full, club: $0.club, yards: $0.yards) }
        }
        return all
    }

    /// The swing button: first tap marks where you hit from; the next tap (at the ball) measures the shot and
    /// starts the next one from there.
    func markShot() {
        guard let here = gps else {
            // No usable fix yet: say so on the Lock Screen rather than doing nothing.
            shotNotice = ("No GPS fix yet. Try again in a moment", .now)
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            refreshLiveActivity()
            return
        }
        // A second tap within 10 seconds and 5 yards is the same tap (owner's P6).
        if let m = lastMark, Date().timeIntervalSince(m.at) < 10, Geo.yards(m.spot, here) < 5 { return }
        lastMark = (here, .now)
        usageEvent("tap_at_ball", hole: currentHole)
        // The first tap starts the round (and its Lock Screen Live Activity), on the course or not.
        if !playing {
            beginRound(type: roundType, startingHole: currentHole)
            Task { await finishStartingRound() }
        }
        if let from = shotFrom {
            let yards = Int(Geo.yards(from, here).rounded())
            let onCourse = Course.isOnCourse(here) && Course.isOnCourse(from)
            let toPin: Int? = Int(Geo.yards(here, hole.green).rounded())
            var list = phoneShots[currentHole] ?? []
            list.append(PhoneShot(from: from, to: here, yards: yards))
            phoneShots[currentHole] = list
            let callout = onCourse ? ShotLog.record(yards: yards) : nil
            if onCourse && ClubLog.enabled { clubPickIndex = list.count - 1; clubPickSuggested = shotFromSuggested }
            if list.count == 1, !ClubSuggest.asked, !Self.tournamentMode { askClubSuggest = true }
            shotFlash = ShotFlashInfo(shotNumber: list.count, yards: yards, toPin: toPin, callout: callout)
            if onCourse && yards <= 1000 && yards > longestToday {
                longestToday = yards
                UserDefaults.standard.set(yards, forKey: Self.longestKey())
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            shotNotice = ("✓ Shot \(list.count): \(Dist.text(yards)) · \(Dist.text(toPin ?? 0)) to pin", .now)
            let next = clubSuggestion(at: here)
            speak("Shot \(list.count), \(Dist.spoken(yards))." + (callout.map { " \($0)" } ?? "") + " You are \(Dist.spoken(toPin ?? 0)) from the pin."
                  + (next.map { " Suggested club: \($0.spokenName)." } ?? ""))
        } else {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            shotNotice = ("✓ Shot \((phoneShots[currentHole]?.count ?? 0) + 1) marked", .now)
        }
        shotFrom = here
        shotFromSuggested = clubSuggestion(at: here)
        saveRound()
        liveActivity.noteUse()
        refreshLiveActivity()
    }

    /// Club picked after a shot (club tracking): saved with the shot and in the club history.
    func setClub(_ club: Club?) {
        defer { clubPickIndex = nil; clubPickSuggested = nil }
        if club != nil { usageEvent("club_pick", hole: currentHole) }
        guard let i = clubPickIndex, var list = phoneShots[currentHole], list.indices.contains(i), let club else { return }
        list[i].club = club
        phoneShots[currentHole] = list
        ClubLog.record(club, yards: list[i].yards)
        saveRound()
    }

    func clearShots() {
        phoneShots[currentHole] = nil
        shotFrom = nil
        saveRound()
    }

    /// Strokes the shot count suggests: shots marked plus the one in progress.
    var shotBasedScore: Int { max(1, holeShots.count + (shotFrom != nil ? 1 : 0)) }

    /// Score shown in the dock: what's entered, else what the shots suggest.
    var displayScore: Int? {
        if skipped.contains(currentHole) { return nil }
        if let s = scores[currentHole], s > 0 { return s }
        return (shotFrom != nil || !holeShots.isEmpty) ? shotBasedScore : nil
    }

    // MARK: Scoring (website dock)

    /// "In the cup": records the score from the shot count and offers the next hole.
    func cupIn() {
        // One of the three haptics the owner wants (swing tap, In the hole, set pin), plus the ball in the cup.
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        OpeningSound.play("cup_rattle", volume: 0.8)
        let final = scores[currentHole] ?? shotBasedScore
        usageEvent("in_the_hole", hole: currentHole)
        skipped.remove(currentHole)
        shotFrom = nil
        holeComplete = true
        Task { await setScore(hole: currentHole, strokes: final) }
        if currentHole < roundHoles.upperBound {
            holePromptFromTee = false
            holePrompt = currentHole + 1
        }
    }

    func adjustScore(_ delta: Int) {
        let next = max(1, min(30, (scores[currentHole] ?? shotBasedScore) + delta))
        skipped.remove(currentHole)
        Task { await setScore(hole: currentHole, strokes: next) }
    }

    /// "Pick up": the hole counts as skipped (no score) and play moves on.
    func skipHole() {
        skipped.insert(currentHole)
        scores[currentHole] = nil
        putts[currentHole] = nil
        shotFrom = nil
        holeComplete = true
        saveRound()
        pushToWatch()
        refreshLiveActivity()
    }

    func unskipHole() {
        skipped.remove(currentHole)
        holeComplete = false
        saveRound()
    }

    /// "Keep score" from the Play tab: a card for this round, starting on the hole you're on.
    func startScoring() async {
        await startRound(type: .open, startingHole: currentHole)
    }

    // MARK: Moving between holes

    /// Any hole change: clears the shot in progress and the hole prompt (website `goToHole`).
    func moveTo(_ number: Int) {
        guard number != currentHole else { holePrompt = nil; return }
        goToHole(number)
        shotFrom = nil
        holeComplete = scores[number] != nil || skipped.contains(number)
        holePrompt = nil
        teeCandidate = nil
        saveRound()     // goToHole saved before holeComplete changed; save again so a relaunch matches
    }

    /// A hole picked by hand: don't then offer a tee you're standing next to (website `pickHole`).
    func pickHole(_ number: Int) {
        if let here = gps {
            for h in course.holes where h.number != number {
                if nearestTeeYards(h, from: here) <= 45 { dismissedTees.insert(h.number) }
            }
        }
        // Picking a hole outside a front/back nine turns the round into an open one, so every hole is reachable;
        // the finished round is still classified from the holes actually played.
        if !roundHoles.contains(number) { roundType = .open }
        moveTo(number)
    }

    func nextHole() { if currentHole < roundHoles.upperBound { moveTo(currentHole + 1) } }
    func previousHole() { if currentHole > roundHoles.lowerBound { moveTo(currentHole - 1) } }

    func declineHolePrompt() {
        if let p = holePrompt { dismissedTees.insert(p) }
        holePrompt = nil
    }

    func nearestTeeYards(_ h: Hole, from c: Coordinate) -> Double {
        h.tees.values.map { Geo.yards(c, $0.coordinate) }.min() ?? .infinity
    }

    /// Run on every GPS fix: when you walk onto another hole's tee (20 yds, two readings in a row), ask
    /// "Moving to Hole N?". Same rules as the website.
    func checkForNextTee() {
        guard onHoleScreen, let here = location.coordinate, (location.accuracyMeters ?? 99) <= 23 else { return }  // 25 yds
        let zone = 20.0, clear = 45.0
        for n in dismissedTees {
            if let h = course.hole(n), nearestTeeYards(h, from: here) > clear { dismissedTees.remove(n) }
        }
        if let p = holePrompt {
            if holePromptFromTee, let h = course.hole(p), nearestTeeYards(h, from: here) > clear { holePrompt = nil }
            return
        }
        if nearestTeeYards(hole, from: here) <= zone { teeCandidate = nil; return }           // at your own tee
        if !holeComplete && Geo.yards(here, hole.green) <= 25 { teeCandidate = nil; return }  // still putting
        let candidates = roundHoles.filter { n in
            n != currentHole && !dismissedTees.contains(n) && course.hole(n).map { nearestTeeYards($0, from: here) <= zone } == true
        }
        guard !candidates.isEmpty else { teeCandidate = nil; return }
        let pick = candidates.contains(currentHole + 1) ? currentHole + 1
            : candidates.min { nearestTeeYards(course.hole($0)!, from: here) < nearestTeeYards(course.hole($1)!, from: here) }!
        let count = teeCandidate?.hole == pick ? (teeCandidate!.count + 1) : 1
        teeCandidate = (pick, count)
        if count >= 2 {
            // Simple mode (list 4 item 5b): no question, just move to the hole whose tee you're on.
            if AppMode.isSimple { teeCandidate = nil; moveTo(pick); speak("Hole \(pick).") ; return }
            holePromptFromTee = true
            holePrompt = pick
        }
    }

    /// Start screen: the hole you're closest to (on the line from any tee to its green), if within 250 yds,
    /// plus up to three near ones to outline.
    func nearestHoles() -> (best: Int?, near: [Int]) {
        guard let here = location.coordinate, (location.accuracyMeters ?? 999) <= 137 else { return (nil, []) }  // 150 yds
        let ranked = course.holes.map { h in
            (h.number, h.tees.values.map { Self.yardsToSegment(here, $0.coordinate, h.green) }.min() ?? .infinity)
        }.sorted { $0.1 < $1.1 }
        guard let first = ranked.first, first.1 <= 250 else { return (nil, []) }
        return (first.0, ranked.prefix(3).filter { $0.1 <= 300 }.map(\.0))
    }

    /// Yards from `p` to the segment a–b (flat-earth, fine at golf-hole scale).
    static func yardsToSegment(_ p: Coordinate, _ a: Coordinate, _ b: Coordinate) -> Double {
        let k = cos(p.lat * .pi / 180)
        let ax = (a.lng - p.lng) * k, ay = a.lat - p.lat, bx = (b.lng - p.lng) * k, by = b.lat - p.lat
        let dx = bx - ax, dy = by - ay
        let len2 = dx * dx + dy * dy
        let t = len2 > 0 ? max(0, min(1, -(ax * dx + ay * dy) / len2)) : 0
        let cx = ax + t * dx, cy = ay + t * dy
        return (cx * cx + cy * cy).squareRoot() * 111_320 * 1.09361
    }

    // MARK: Watching GPS and weather

    /// Every second while the app runs: the tee check (the website runs it on each GPS update).
    func gpsLoop() async {
        while !Task.isCancelled {
            checkForNextTee()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Temperature, rain timing and forecast every 10 minutes; radar every 5 while it's on.
    func weatherLoop() async {
        var tick = 0
        while !Task.isCancelled {
            if tick % 2 == 0, let w = try? await CourseWeather.fetch() { weather = w }
            if radarOn, let r = try? await RadarFrame.latest() { radar = r }
            tick += 1
            try? await Task.sleep(for: .seconds(300))
        }
    }

    // MARK: Helpers

    func speak(_ text: String) {
        Speech.shared.say(text)
    }

    static func longestKey(_ d: Date = .now) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return "longest-" + f.string(from: d)
    }

    static func loadLongestToday() -> Int { UserDefaults.standard.integer(forKey: longestKey()) }
}

/// Spoken shot distances (the website uses the browser's speech; this is the same idea with the iPhone's voice).
/// Speaks over other audio (ducking music) and while the phone is locked, so the Lock Screen shot button can read
/// the shot out (owner's P6); needs the `audio` background mode. The session is let go after each line.
@MainActor
final class Speech: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speech()
    private let synth = AVSpeechSynthesizer()
    override init() {
        super.init()
        synth.delegate = self
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard !self.synth.isSpeaking else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
    /// Sound on/off (the Play screen's Sound button), remembered.
    var enabled: Bool { UserDefaults.standard.object(forKey: "soundOn") as? Bool ?? true }
    func stop() { synth.stopSpeaking(at: .immediate) }
    func say(_ text: String) {
        // Only while the app is open on screen (owner, 2026-12-20): nothing is spoken in the background or locked.
        guard enabled, OpeningSound.onScreen else { return }
        synth.stopSpeaking(at: .immediate)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = VoiceChoice.voice
        u.rate = AVSpeechUtteranceDefaultSpeechRate * (AppMode.isSimple ? 0.8 : 0.95)
        synth.speak(u)
    }
}

/// Every shot measured on the course with the swing button, kept on this phone, for the shot screen's praise.
/// Balanced so it stays special (owner, 2026-12-12): at most one line per shot, "Longest shot today!" only after the
/// first 5 shots of the day, and "Your 3rd longest ever" only for the top 5 once 50 or more shots are logged.
@MainActor
enum ShotLog {
    private static let allKey = "shotLogYards"

    static func record(yards: Int, now: Date = .now) -> String? {
        guard yards >= 1, yards <= 600 else { return nil }
        let d = UserDefaults.standard
        var all = d.array(forKey: allKey) as? [Int] ?? []
        let dayKey = "shotLogDay-" + AppModel.longestKey(now).dropFirst("longest-".count)
        var today = d.array(forKey: dayKey) as? [Int] ?? []
        defer {
            all.append(yards)
            if all.count > 5000 { all.removeFirst(all.count - 5000) }
            today.append(yards)
            d.set(all, forKey: allKey)
            d.set(today, forKey: dayKey)
        }
        if all.count >= 50 {
            let rank = all.filter { $0 > yards }.count + 1
            if rank <= 5 { return rank == 1 ? "Your longest shot ever!" : "Your \(ordinal(rank)) longest ever!" }
        }
        if today.count >= 5, let best = today.max(), yards > best { return "Longest shot today!" }
        return nil
    }

    static func ordinal(_ n: Int) -> String {
        switch n { case 1: "1st"; case 2: "2nd"; case 3: "3rd"; default: "\(n)th" }
    }

    /// Shot count logged overall (for the Me tab and the share report).
    static var total: Int { (UserDefaults.standard.array(forKey: allKey) as? [Int])?.count ?? 0 }
}

/// Club tracking (owner, 2026-12-12): off by default, asked once, switch on the Me tab. Keeps each club's shot
/// distances on this phone and suggests a club for the distance you have left.
@MainActor
/// Club suggestions on the phone, like the Watch (change list 10): the club in your bag nearest the plays-like
/// distance. The distances are the ones in Club distances, except that a club you've tracked at least 3 times uses
/// your real (median) distance instead. Off in Tournament mode and when switched off.
enum ClubSuggest {
    static let key = "clubSuggestOn"
    static let askedKey = "clubSuggestAsked"
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    static var asked: Bool { UserDefaults.standard.bool(forKey: askedKey) }
    static var active: Bool { on && !AppModel.tournamentMode }

    /// The bag with learned distances in place of typed ones.
    static var bag: ClubDistances {
        var c = WatchBridge.shared.clubs
        for (club, yards) in ClubLog.typical { c.set(club, yards: yards, at: c.editedAt) }
        return c
    }

    /// The suggested club for `playsLike` yards; nil when off, on the green or too far for any club... (no clubs).
    static func club(forPlaysLike playsLike: Int) -> Club? {
        guard active, playsLike >= 20 else { return nil }
        return bag.suggestion(forPlaysLike: playsLike)
    }
}

extension AppModel {
    /// The suggested club from `spot` to today's pin, by plays-like distance when there is one.
    func clubSuggestion(at spot: Coordinate) -> Club? {
        guard ClubSuggest.active else { return nil }
        let toPin = Int(Geo.yards(spot, hole.green).rounded())
        guard toPin <= 700 else { return nil }
        let pl = PlaysLike.compute(from: spot, to: hole.green, terrain: terrain, wind: wind)?.yards ?? toPin
        return ClubSuggest.club(forPlaysLike: pl)
    }

    /// The suggestion shown by the To pin box: from where you stand on the course, otherwise from your tee.
    var clubSuggestionHere: Club? {
        clubSuggestion(at: location.isOnCourse ? (location.coordinate ?? hole.tee(tee).coordinate) : hole.tee(tee).coordinate)
    }
}

enum ClubLog {
    static var enabled: Bool { FeatureFlags.clubSelection && UserDefaults.standard.bool(forKey: "clubTracking") }
    private static let key = "clubLog"
    /// The clubs offered after a shot, in bag order.
    static let picker: [Club] = [.driver, .wood3, .wood5, .hybrid, .iron4, .iron5, .iron6, .iron7, .iron8, .iron9, .pw, .gw, .sw, .lw, .putter]

    static func record(_ club: Club, yards: Int) {
        guard club != .putter, yards > 0, yards <= 400 else { return }
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: [Int]] ?? [:]
        var list = all[club.rawValue] ?? []
        list.append(yards)
        if list.count > 60 { list.removeFirst(list.count - 60) }
        all[club.rawValue] = list
        UserDefaults.standard.set(all, forKey: key)
    }

    /// Typical (median) distance for each club with at least 3 shots.
    static var typical: [Club: Int] {
        let all = UserDefaults.standard.dictionary(forKey: key) as? [String: [Int]] ?? [:]
        var out: [Club: Int] = [:]
        for (k, v) in all where v.count >= 3 {
            guard let c = Club(rawValue: k) else { continue }
            out[c] = v.sorted()[v.count / 2]
        }
        return out
    }

    /// The club whose typical distance is closest to `yards` (within 15 yards), from your own history.
    static func suggest(for yards: Int) -> (club: Club, typical: Int)? {
        guard enabled, yards >= 40, yards <= 320 else { return nil }
        guard let best = typical.min(by: { abs($0.value - yards) < abs($1.value - yards) }), abs(best.value - yards) <= 15 else { return nil }
        return (best.key, best.value)
    }
}
