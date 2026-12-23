import Foundation
import Observation
import UIKit
import MGGKit

/// Everything the iPhone screens share: course (with today's pins), the signed-in golfer, the round
/// in progress, scores, lightning and GPS.
@MainActor
@Observable
final class AppModel {
    /// One model for the app and its Siri / Shortcuts intents (which can run with the app in the background).
    static let shared = AppModel()

    let api = APIClient()
    let location = LocationTracker()
    let sync = PhoneSync()
    let lightningNotifier = LightningNotifier()
    let liveActivity = LiveActivityController()
    /// Slope mode on the 3D green fills the screen: Play hides every panel and the tab bar (owner, 2026-12-14).
    var fullScreenSlope = false
    /// The fly-through plays on a clean screen: Play hides every panel and the tab bar (owner, change list 8).
    var fullScreenFly = false
    /// View from here fills the screen (change list 11): the tab bar hides too.
    var fullScreenView = false
    let widgets = WidgetBridge()
    /// Anonymous usage waiting to be sent (see AppModel+Usage.swift).
    @ObservationIgnored var usage = UsageLog()
    @ObservationIgnored var usageSending = false
    /// Per-user performance and diagnostics (change list 5; PerfMonitor.swift).
    @ObservationIgnored let diagnostics = DiagnosticsCollector()

    var course = Course.bundled()
    var user: User?
    var currentHole = AppModel.debugStartHole {
        didSet {
            watch.phoneHole(currentHole); pushToWatch(); refreshLiveActivity()
            if currentHole != oldValue { usageHoleChanged(); diagnostics.holeChanged(from: oldValue) }
        }
    }
    /// Simulator checks only: `-MGGHole 18` opens Play on that hole, so the unattended graphics loop can take
    /// screenshots of any hole with simctl (it cannot tap). Always hole 1 in a release build.
    #if DEBUG
    static var debugStartHole: Int { max(1, min(18, UserDefaults.standard.integer(forKey: "MGGHole"))) }
    #else
    static let debugStartHole = 1
    #endif
    var tee: TeeKind = TeeKind(rawValue: UserDefaults.standard.string(forKey: "tee") ?? "") ?? .mens {
        didSet { UserDefaults.standard.set(tee.rawValue, forKey: "tee"); pushToWatch() }
    }

    var round: CreateRoundResponse?
    /// A round is on (with or without a card or an account): drives the Lock Screen Live Activity.
    var playing = false
    var scores: [Int: Int] = [:]
    /// Optional putts per hole. The Worker has no putts column, so these stay on this phone.
    var putts: [Int: Int] = [:]
    /// Shots tracked by the Watch (auto-detected swings and marks), by hole. Kept on this phone only.
    var shots: [Int: [TrackedShot]] = [:]
    /// What the golfer started (all 18, a nine, or just play), for net strokes and the summary.
    var roundType: RoundType = .all18
    /// The round just finished, shown as a summary sheet; the last one is kept to reopen later.
    var finishedRound: FinishedRound?
    var lastFinishedRound: FinishedRound? = AppModel.loadLastFinished()
    /// Handicap index typed in the Me tab (kept on this phone; the website profile has none yet).
    var localHandicapIndex: Double? = UserDefaults.standard.object(forKey: "handicapIndex") as? Double {
        didSet {
            if let v = localHandicapIndex { UserDefaults.standard.set(v, forKey: "handicapIndex") }
            else { UserDefaults.standard.removeObject(forKey: "handicapIndex") }
        }
    }
    /// Holes whose score is saved on this phone but not yet accepted by the server (spotty coverage on
    /// the course). Retried automatically; shown to the golfer so they know nothing is lost.
    var unsyncedHoles: Set<Int> = []
    var lightningAlert: LightningRule.Alert?
    var lightningCheckedAt: Date?
    /// Current wind at the course (drawn as moving lines on the hole map).
    var wind: Wind?
    var message: String?
    /// The round was paused with the Play screen's Pause button (owner, list 4 item 8). Kept across launches; a paused
    /// round is never ended for being idle, and the next open asks "Continue this round" or "Start a new round".
    var paused = UserDefaults.standard.bool(forKey: "roundPaused") {
        didSet { UserDefaults.standard.set(paused, forKey: "roundPaused") }
    }
    /// Set at launch when a paused round was found, to ask what to do with it.
    var askPausedRound = false
    /// Everyone's scores when friends play this round together (AppModel+Friends.swift).
    var sharedCard: RoundCard?

    // MARK: Play screen state (matches the website; logic in AppModel+Play.swift)

    /// Past the "Which hole are you starting on?" screen (a restored round skips it).
    var onHoleScreen = false
    /// Where "Tap before swing" was pressed; nil when no shot is in progress.
    var shotFrom: Coordinate?
    /// The Lock Screen's confirmation of the last shot-button tap (owner's P6), and when it was made.
    var shotNotice: (text: String, at: Date)?
    /// Where and when the shot button last took a spot, to ignore a double tap (10 s and 5 yds).
    var lastMark: (spot: Coordinate, at: Date)?
    /// Shots measured on the phone, by hole (tap before swing, tap at ball).
    var phoneShots: [Int: [PhoneShot]] = [:]
    /// The big distance card after a shot (closes itself after 7 s).
    var shotFlash: ShotFlashInfo?
    /// Which of this hole's shots is waiting for a club (club tracking), shown after the shot card closes.
    var clubPickIndex: Int?
    /// The club suggested where the shot being picked for was hit from: pre-selected in the club pick (change list 10).
    var clubPickSuggested: Club?
    /// The club suggested at the spot the current shot starts from ("Tap before swing" / the last "Tap at ball").
    var shotFromSuggested: Club?
    /// Ask once, after the first drive, whether club suggestions should be on (change list 10).
    var askClubSuggest = false
    /// "Sign in to save this round and your stats" (guests, after 4-5 holes; once a round).
    var askSaveRound = false
    /// Sent with the push token: weather alerts go only to phones in a round.
    var pushPlaying: Bool?
    /// Longest measured shot today (kept per day on this phone).
    var longestToday: Int = AppModel.loadLongestToday()
    /// The current hole is holed out or picked up (shows the Next hole button).
    var holeComplete = false
    /// Holes picked up (skipped) this round.
    var skipped: Set<Int> = []
    /// "Moving to Hole N?" sheet; set when you walk onto another hole's tee.
    var holePrompt: Int?
    var holePromptFromTee = false
    var dismissedTees: Set<Int> = []
    var teeCandidate: (hole: Int, count: Int)?
    /// Temperature, rain timing and forecast.
    var weather: CourseWeather?
    /// Admins can set today's pins (asked of the server; the list isn't in the app).
    var isAdmin = false
    /// Signed in but the account doesn't say member or guest yet: ask once.
    var askPlayerType = false
    /// Latest rain-radar frame while the Radar button is on.
    var radar: RadarFrame?
    var radarOn = false {
        didSet { if radarOn { usageEvent("radar"); Task { radar = try? await RadarFrame.latest() } } }
    }

    var hole: Hole { course.hole(currentHole) ?? course.holes[0] }

    /// Front/middle/back from where you're standing (anywhere, owner 2026-12-13: always show the distance),
    /// otherwise from your tee.
    var yardages: GreenYardages {
        let spot = location.coordinate ?? hole.tee(tee).coordinate
        return course.yardages(from: spot, to: hole)
    }

    /// The LiDAR ground, for the plays-like slope (loaded off the main thread at launch).
    var terrain: TerrainGrid?

    /// Tournament mode (owner's P5): no plays-like or club suggestions, as in competition rules. Slope stays (owner, 2026-12-14).
    static var tournamentMode: Bool { UserDefaults.standard.bool(forKey: "tournamentMode") }

    /// "Plays like" to the middle (or today's pin): slope, wind and temperature. Nil within 30 or beyond 250 yds,
    /// and in Tournament mode.
    var playsLike: PlaysLike? {
        guard !Self.tournamentMode else { return nil }
        let spot = location.isOnCourse ? location.coordinate! : hole.tee(tee).coordinate
        return PlaysLike.compute(from: spot, to: hole.green, terrain: terrain, wind: wind)
    }

    /// The profile's handicap if the website ever sends one, otherwise the one entered on this phone.
    var handicapIndex: Double? { user?.handicap_index ?? localHandicapIndex }

    /// Gross, net, putts and nines for the card in progress.
    var summary: RoundSummary {
        RoundSummary(course: course, type: roundType, strokes: scores, putts: putts, handicapIndex: handicapIndex)
    }

    var totalStrokes: Int { scores.values.reduce(0, +) }
    var parForScoredHoles: Int { scores.keys.compactMap { course.hole($0)?.par }.reduce(0, +) }

    func start() async {
        VoiceChoice.lookUp()   // picks the one British male voice before anything speaks
        location.start()
        usageEvent("app_open")
        diagnostics.start(model: self)
        // The Lock Screen's swing button runs this without unlocking the phone.
        SwingIntent.handler = { [weak self] in self?.markShot() }
        Task { terrain = await Task.detached(priority: .utility) { CourseShapes.terrain }.value }
        sync.onWatchScore = { [weak self] s in
            Task {
                await self?.setScore(hole: s.hole, strokes: s.strokes)
                if let p = s.putts { self?.setPutts(hole: s.hole, putts: p) }
            }
        }
        sync.onWatchShots = { [weak self] s in self?.receiveShots(s) }
        connectWatch()
        sync.activate()
        restoreRoundOnce()
        #if DEBUG
        loadDemoRoundIfAsked()
        #endif
        async let pins: Void = refreshPins()
        async let me: Void = refreshUser()
        _ = await (pins, me)
        pushToWatch()
        await registerForPushIfAllowed()
        async let wind: Void = windLoop()
        async let weatherTask: Void = weatherLoop()
        async let gpsTask: Void = gpsLoop()
        async let live: Void = liveActivityLoop()
        async let usageTask: Void = usageLoop()
        async let shared: Void = sharedCardLoop()
        await lightningLoop()
        _ = await (wind, live, weatherTask, gpsTask, usageTask, shared)
    }

    /// Wind every 10 minutes (Open-Meteo updates about every 15).
    func windLoop() async {
        while !Task.isCancelled {
            if let w = try? await Wind.fetch() {
                wind = w
                if lightningCheckedAt != nil { widgets.publish(wind: w, lightning: lightningAlert) }
            }
            try? await Task.sleep(for: .seconds(600))
        }
    }

    // MARK: Account

    func refreshUser() async {
        guard api.isSignedIn else { user = nil; isAdmin = false; return }
        #if DEBUG
        // Simulator checks only (milesgrant://debug-signin): a stand-in account, so every sign-in path can be
        // tested without a real password. Never in a release build.
        if UserDefaults.standard.bool(forKey: "MGGDebugFakeUser") {
            user = try? JSONDecoder().decode(User.self, from: Data(#"{"id":"debug-user","email":"tester@example.invalid","full_name":"Test Golfer","player_type":"member"}"#.utf8))
            isAdmin = false; askPlayerType = false
            return
        }
        #endif
        user = try? await api.me()
        // The server says who is an admin (is_admin on /api/me); an older server is asked the old way.
        if let flag = user?.is_admin { isAdmin = flag } else { isAdmin = await api.isAdmin() }
        askPlayerType = user != nil && user?.player_type == nil
    }

    /// Saves member/guest on the account; true when it worked.
    /// Me > Edit: a new display name. Returns a problem to show, or nil when saved.
    func saveDisplayName(_ raw: String) async -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...40).contains(name.count) else { return "Use 1 to 40 letters." }
        do { user = try await api.setDisplayName(name); return nil }
        catch { return (error as? APIError)?.message ?? NetworkProblem(error).message }
    }

    func savePlayerType(_ type: PlayerType) async -> Bool {
        do {
            try await api.setPlayerType(type)
            user?.player_type = type.rawValue
            askPlayerType = false
            return true
        } catch { return false }
    }

    func signedIn(callback: URL) async {
        if api.completeSignIn(callback: callback) {
            await refreshUser()
            NotificationCenter.default.post(name: .mggSignedIn, object: nil)
            await attachRoundAfterSignIn()
            pushToWatch()
            await sendPushToken()
        } else {
            message = "Sign-in didn't finish. Please try again."
        }
    }

    func signOut() async {
        await api.signOut()
        user = nil
        isAdmin = false
        pushToWatch()
        await sendPushToken()   // keep lightning alerts, no longer linked to the account
    }

    /// Deletes the account and everything saved with it on the server, then signs out here and on the Watch.
    /// Returns a plain-language problem if it couldn't be done (nothing is deleted in that case).
    func deleteAccount() async -> String? {
        do {
            try await api.deleteAccount()
            PasswordVault.clear()
            user = nil
            pushToWatch()
            await sendPushToken()
            return nil
        } catch {
            return NetworkProblem(error).message
        }
    }

    // MARK: Pins

    func refreshPins() async {
        if let pins = try? await api.pins() { course.apply(pins: pins) }
    }

    // MARK: Round & scoring

    func startRound(type: RoundType, startingHole: Int? = nil) async {
        beginRound(type: type, startingHole: startingHole)
        await finishStartingRound()
    }

    /// The local part of starting a round: fresh card, playing, and the Lock Screen Live Activity requested right
    /// away (Activity.request only works while the app is in front, which it is when this runs from a tap).
    func beginRound(type: RoundType, startingHole: Int? = nil) {
        scores = [:]
        putts = [:]
        shots = [:]
        phoneShots = [:]
        skipped = []
        holeComplete = false
        shotFrom = nil
        roundType = type
        unsyncedHoles = []
        currentHole = startingHole ?? (type == .back9 ? 10 : 1)
        onHoleScreen = true
        liveActivity.end(final: nil)
        playing = true
        paused = false
        diagnostics.roundStarted()
        pushPlaying = true
        UserDefaults.standard.set(false, forKey: "savePromptShown")
        if user == nil { Task { await guestPing("round_start", hole: nil) } }
        UserDefaults.standard.set(Date(), forKey: "roundStartedAt")
        UserDefaults.standard.removeObject(forKey: Self.lastScoreKey)
        if let w = weather { UserDefaults.standard.set(Self.weatherLine(w), forKey: "roundStartWeather") }
        saveRound()
        refreshLiveActivity()
    }

    /// The network part of starting a round: the account's round, the Watch, push permission.
    func finishStartingRound() async {
        if user != nil {
            do { round = try await api.createRound(tee: tee, type: roundType) } catch {
                // Score on the phone anyway; the round just won't be saved to the account.
                message = NetworkProblem(error) == .offline
                    ? "You're offline, so this round is kept on this phone only. Yardages and scoring work as normal."
                    : NetworkProblem(error).message
            }
        } else {
            round = nil
        }
        watch.phoneStartedRound(hole: currentHole, roundPlayerId: round?.roundPlayer.id)
        saveRound()
        pushToWatch()
        refreshLiveActivity()
        // Lightning alerts matter once you're playing, so this is when we ask to send them.
        // Once allowed, the server can push lightning alerts even when the app is closed.
        if await lightningNotifier.requestPermission() { await registerForPushIfAllowed() }
    }

    func setScore(hole: Int, strokes: Int) async {
        let isNew = scores[hole] == nil
        scores[hole] = strokes
        UserDefaults.standard.set(Date(), forKey: Self.lastScoreKey)
        if user == nil, isNew { Task { await guestPing("hole", hole: hole) } }
        // Guests only, and there are none from 1.0 (change list 11): never while signed in, even before the account loads.
        if user == nil, !api.isSignedIn, playing, scores.count >= 4, !UserDefaults.standard.bool(forKey: "savePromptShown") {
            UserDefaults.standard.set(true, forKey: "savePromptShown")
            askSaveRound = true
        }
        putts[hole] = Putts.clamp(putts[hole], strokes: strokes)
        watch.phoneScore(hole: hole, strokes: strokes, putts: putts[hole])
        unsyncedHoles.insert(hole)
        saveRound()
        pushToWatch()
        refreshLiveActivity()
        guard let rp = round?.roundPlayer.id else { if user == nil { unsyncedHoles.remove(hole) }; return }
        // The Watch already posted these strokes (it scores on its own when the phone is away).
        if watchPosted(hole: hole, roundPlayerId: rp) { unsyncedHoles.remove(hole); saveRound(); return }
        do {
            try await uploadHole(hole, roundPlayerId: rp, strokes: strokes)
            unsyncedHoles.remove(hole)
            watch.phonePosted(roundPlayerId: rp, hole: hole, strokes: strokes)
            saveRound()
        } catch {
            message = "Saved on this phone; will retry when back online."
        }
    }

    /// Putts are optional and on-device only; `nil` clears them. Needs strokes on the hole first.
    func setPutts(hole: Int, putts value: Int?) {
        putts[hole] = Putts.clamp(value, strokes: scores[hole])
        saveRound()
        if let rp = round?.roundPlayer.id, let s = scores[hole] {
            Task { try? await uploadHole(hole, roundPlayerId: rp, strokes: s) }
        }
    }

    // MARK: Shots (from the Watch)

    /// The Watch's latest shots for a hole. Clubs picked here more recently than on the Watch are kept.
    func receiveShots(_ s: WatchShots) {
        let merged = s.shots.mergingClubs(from: shots[s.hole] ?? [])
        shots[s.hole] = merged.isEmpty ? nil : merged
        saveRound()
    }

    /// Club picked (or cleared) for a shot on the scorecard; the Watch gets it with the next state.
    func setClub(_ club: Club?, for shot: TrackedShot) {
        guard let i = shots[shot.hole]?.firstIndex(where: { $0.id == shot.id }) else { return }
        shots[shot.hole]![i].club = club
        shots[shot.hole]![i].clubSetAt = .now
        saveRound()
        pushToWatch()
    }

    /// Re-sends any scores that didn't reach the server earlier. Safe to call often; it's a no-op when
    /// everything is in sync or there's no account round to save into.
    func syncPendingScores() async {
        guard !unsyncedHoles.isEmpty, let rp = round?.roundPlayer.id else { return }
        for hole in unsyncedHoles.sorted() {
            guard let strokes = scores[hole] else { unsyncedHoles.remove(hole); continue }
            if watchPosted(hole: hole, roundPlayerId: rp) { unsyncedHoles.remove(hole); continue }
            do {
                try await uploadHole(hole, roundPlayerId: rp, strokes: strokes)
                unsyncedHoles.remove(hole)
                watch.phonePosted(roundPlayerId: rp, hole: hole, strokes: strokes)
            } catch {
                break // still offline; try again on the next pass
            }
        }
        saveRound()
    }

    /// Pause: stops the Lock Screen round and background GPS; scores and shots stay saved.
    func pauseRound() {
        guard playing else { return }
        paused = true
        liveActivity.end(final: nil)
        location.keepRunningInBackground(false)
        saveRound()
    }

    func resumeRound() {
        paused = false
        askPausedRound = false
        // Coming back counts as activity, so the 2-hour idle end starts again from now.
        UserDefaults.standard.set(Date(), forKey: Self.lastScoreKey)
        refreshLiveActivity()
    }

    /// "Start a new round" on a paused one: it is finished and saved (no summary), then the hole picker shows.
    func discardPausedRound() async {
        askPausedRound = false
        paused = false
        await finishRound()
        finishedRound = nil
        onHoleScreen = false
    }

    func finishRound() async {
        paused = false
        liveActivity.end(final: liveActivityState)
        diagnostics.roundEnded(hole: currentHole, roundId: round?.round.id)
        playing = false
        watch.phoneEndedRound()
        if user == nil { Task { await guestPing("round_end", hole: nil) } }
        Task { await flushUsage() }
        pushPlaying = false
        Task { await sendPushToken() }
        location.keepRunningInBackground(false)
        if !scores.isEmpty {
            let all = roundShots
            let d = UserDefaults.standard
            let started = d.object(forKey: "roundStartedAt") as? Date
            let weatherText = weather.map(Self.weatherLine) ?? d.string(forKey: "roundStartWeather")
            var done = FinishedRound(type: roundType, tee: tee, strokes: scores, putts: putts, handicapIndex: handicapIndex,
                                     shots: all.isEmpty ? nil : all, startedAt: started, weather: weatherText)
            // Personal best: a complete 18, front 9 or back 9 that beats this phone's best for that kind.
            let s = done.summary(course: course)
            let full = (roundType == .all18 && s.total.holesPlayed == 18) || ((roundType == .front9 || roundType == .back9) && s.total.holesPlayed == 9)
            if full {
                let key = "best-\(roundType.rawValue)"
                let best = d.object(forKey: key) as? Int
                if best.map({ s.total.gross < $0 }) ?? true {
                    done.personalBest = best != nil
                    d.set(s.total.gross, forKey: key)
                }
            }
            finishedRound = done
            lastFinishedRound = done
            UserDefaults.standard.set(try? JSONEncoder().encode(done), forKey: "lastFinishedRound")
        }
        // A part-played round (front 9 yesterday, back 9 today) can be picked up again from the daily opening screen.
        if !scores.isEmpty && scores.count + skipped.count < roundHoles.count {
            saveRound()
            UserDefaults.standard.set(UserDefaults.standard.data(forKey: "round"), forKey: "resumableRound")
            UserDefaults.standard.set(Date(), forKey: "resumableRoundAt")
        } else {
            UserDefaults.standard.removeObject(forKey: "resumableRound")
        }
        if let r = round?.round {
            let type = RoundType.classify(playedHoles: scores.keys)
            // Upload anything that failed earlier before closing the round.
            if let rp = round?.roundPlayer.id {
                for (h, s) in scores where !watchPosted(hole: h, roundPlayerId: rp) {
                    if (try? await uploadHole(h, roundPlayerId: rp, strokes: s)) != nil {
                        watch.phonePosted(roundPlayerId: rp, hole: h, strokes: s)
                    }
                }
                unsyncedHoles = []
            }
            do { try await api.finalizeRound(id: r.id, type: type) } catch { message = NetworkProblem(error).message }
        }
        round = nil
        scores = [:]
        putts = [:]
        shots = [:]
        phoneShots = [:]
        skipped = []
        holeComplete = false
        shotFrom = nil
        unsyncedHoles = []
        // A finished Back 9 round no longer limits the hole arrows to 10-18 (owner, 2026-12-23).
        roundType = .all18
        saveRound()
        pushToWatch()
    }

    #if DEBUG
    /// Test hook for unattended screenshot checks:
    /// `simctl launch <device> golf.milesgrant.app -MGGDemoRound YES` fills a local card with putts
    /// (add `-MGGDemoSummary YES` to open the round summary too, `-MGGDemoShot YES` for the shot card).
    private func loadDemoRoundIfAsked() {
        let d = UserDefaults.standard
        guard d.bool(forKey: "MGGDemoRound") else { return }
        if localHandicapIndex == nil { localHandicapIndex = 14.3 }
        round = nil
        roundType = .all18
        unsyncedHoles = []
        playing = true
        let extra = [1, 0, 1, 2, 0, 1, 0, 1, 1, 0, 1, 1, -1, 1, 0, 2, 1, 1]
        let puttList = [2, 2, 1, 3, 2, 2, 2, 2, 1, 2, 1, 2, 2, 3, 2, 2, 2, 2]
        scores = [:]; putts = [:]
        for h in course.holes { scores[h.number] = h.par + extra[h.number - 1]; putts[h.number] = puttList[h.number - 1] }
        shots = demoShots()
        currentHole = 4
        if d.bool(forKey: "MGGDemoShot") {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(12))
                shotFlash = ShotFlashInfo(shotNumber: 2, yards: 243, toPin: 128, callout: "Longest shot today!")
            }
        }
        if d.bool(forKey: "MGGDemoSummary") {
            finishedRound = FinishedRound(type: .all18, tee: tee, strokes: scores, putts: putts, handicapIndex: handicapIndex,
                                          shots: shots, startedAt: Date().addingTimeInterval(-4 * 3600 - 12 * 60),
                                          weather: "82° · Partly cloudy · wind 9 mph", personalBest: true)
        }
    }

    /// Watch-style shots on holes 1-3, made by the same ShotTracker the Watch uses.
    private func demoShots() -> [Int: [TrackedShot]] {
        var t = ShotTracker(course: course)
        var time = Date.now.addingTimeInterval(-3600)
        let plan: [(Int, [Double], [Club?])] = [(1, [0, 0.5, 0.86], [.driver, .wood5, .pw]), (2, [0], [.iron8]), (3, [0, 0.9], [.iron9, .lw])]
        for (n, steps, clubs) in plan {
            guard let h = course.hole(n) else { continue }
            t.holeChanged(to: n)
            let a = h.tee(tee).coordinate, g = h.green
            for f in steps {
                t.feed(swing: time, location: Coordinate(lat: a.lat + (g.lat - a.lat) * f, lng: a.lng + (g.lng - a.lng) * f + 0.00012 * (f > 0 ? 1 : 0)))
                time += 180
            }
            // Two putts.
            t.feed(swing: time, location: Coordinate(lat: g.lat + 0.00005, lng: g.lng)); time += 40
            t.feed(swing: time, location: Coordinate(lat: g.lat + 0.000008, lng: g.lng)); time += 300
            for (i, c) in clubs.enumerated() { t.setClub(c, shotId: t.shots[i].id) }
        }
        t.holeChanged(to: 4)
        return t.log.holes
    }
    #endif

    private static func loadLastFinished() -> FinishedRound? {
        UserDefaults.standard.data(forKey: "lastFinishedRound").flatMap { try? JSONDecoder().decode(FinishedRound.self, from: $0) }
    }

    /// "82° · Partly cloudy · wind 9 mph"
    static func weatherLine(_ w: CourseWeather) -> String {
        "\(w.tempF)° · \(CourseWeather.words(code: w.code)) · wind \(w.windMph) mph"
    }

    private struct Saved: Codable {
        var round: CreateRoundResponse?
        var scores: [Int: Int]
        var hole: Int
        var unsynced: [Int]?
        var putts: [Int: Int]?
        var roundType: RoundType?
        var playing: Bool?
        var shots: [Int: [TrackedShot]]?
        var phoneShots: [Int: [PhoneShot]]?
        var skipped: [Int]?
        var holeComplete: Bool?
    }

    /// The round "Continue your last round" would reopen: a paused one, or a part-played one finished in the last
    /// 3 days. Nil if there is none.
    var resumableRound: (holesScored: Int, nextHole: Int, when: Date?)? {
        if playing && paused { return (scores.count, currentHole, nil) }
        guard !playing, let data = UserDefaults.standard.data(forKey: "resumableRound"),
              let at = UserDefaults.standard.object(forKey: "resumableRoundAt") as? Date, Date().timeIntervalSince(at) < 3 * 86400,
              let s = try? JSONDecoder().decode(Saved.self, from: data), !s.scores.isEmpty else { return nil }
        let holes: ClosedRange<Int> = s.roundType == .front9 ? 1...9 : s.roundType == .back9 ? 10...18 : 1...18
        let next = holes.first { s.scores[$0] == nil && !(s.skipped ?? []).contains($0) } ?? s.hole
        return (s.scores.count, next, at)
    }

    /// Picks the paused or part-played round back up, on its next unplayed hole. New scores go to the same round on the
    /// server, which reopens it if it was closed.
    func continueLastRound() {
        if playing && paused { resumeRound(); onHoleScreen = true; return }
        guard let r = resumableRound, let data = UserDefaults.standard.data(forKey: "resumableRound") else { return }
        UserDefaults.standard.set(data, forKey: "round")
        UserDefaults.standard.removeObject(forKey: "resumableRound")
        restoreRound()
        playing = true
        paused = false
        askPausedRound = false
        holeComplete = false
        currentHole = r.nextHole
        onHoleScreen = true
        diagnostics.roundStarted()
        UserDefaults.standard.set(Date(), forKey: Self.lastScoreKey)
        saveRound()
        refreshLiveActivity()
        pushToWatch()
    }

    func saveRound() {
        let data = try? JSONEncoder().encode(Saved(round: round, scores: scores, hole: currentHole,
                                                   unsynced: Array(unsyncedHoles), putts: putts, roundType: roundType,
                                                   playing: playing, shots: shots, phoneShots: phoneShots,
                                                   skipped: Array(skipped), holeComplete: holeComplete))
        UserDefaults.standard.set(data, forKey: "round")
    }

    private var restored = false

    /// Loads the saved round once: at launch, or first from a Siri intent when the app was started in the
    /// background (so a later launch doesn't overwrite what the intent changed).
    func restoreRoundOnce() {
        guard !restored else { return }
        restored = true
        restoreRound()
    }

    /// Moves to another hole and keeps it across launches (Siri "Next hole" may run with the app closed).
    func goToHole(_ number: Int) {
        currentHole = number
        saveRound()
    }

    private func restoreRound() {
        guard let data = UserDefaults.standard.data(forKey: "round"),
              let s = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        round = s.round; scores = s.scores; currentHole = s.hole
        unsyncedHoles = Set(s.unsynced ?? [])
        putts = s.putts ?? [:]
        roundType = s.roundType ?? s.round.flatMap { RoundType(rawValue: $0.round.round_type) } ?? .all18
        playing = s.playing ?? (s.round != nil || !s.scores.isEmpty)
        // A round that already ended keeps no type: a Back 9 round finished on an older build (saved as back9)
        // would otherwise still hold the hole arrows to 10-18 after updating (owner, 2026-12-23).
        if !playing { roundType = .all18 }
        shots = s.shots ?? [:]
        phoneShots = s.phoneShots ?? [:]
        skipped = Set(s.skipped ?? [])
        holeComplete = (s.holeComplete ?? false) && (scores[currentHole] != nil || skipped.contains(currentHole))
        // A round in progress goes straight back to its hole, like the website after a reload.
        if playing { onHoleScreen = true }
        if playing && paused { askPausedRound = true }
        if !playing { paused = false }
    }

    // MARK: Live Activity

    /// What the Lock Screen shows right now: hole, par, yardages, score against par, lightning.
    var liveActivityState: RoundActivityAttributes.ContentState {
        var s = RoundActivityAttributes.ContentState(hole: hole.number, par: hole.par, yardages: yardages, live: location.coordinate != nil,
                                                     toPar: totalStrokes - parForScoredHoles, holesScored: scores.count,
                                                     lightning: lightningAlert)
        s.shotStarted = shotFrom != nil
        if let from = shotFrom, let here = gps { s.shotSoFar = Int(Geo.yards(from, here).rounded()) }
        s.lastShot = holeShots.last?.yards
        if let last = phoneShots[currentHole]?.last { s.lastToPin = Int(Geo.yards(last.to, hole.green).rounded()) }
        // The tap's confirmation stays up for a minute.
        if let n = shotNotice, Date().timeIntervalSince(n.at) < 60 { s.notice = n.text }
        if let w = wind {
            s.windMph = Int(w.mph.rounded())
            s.windArrow = w.arrowDegrees(heading: Geo.bearing(location.isOnCourse ? location.coordinate! : hole.tee(tee).coordinate, hole.green))
        }
        if let p = playsLike, p.adjustment != 0 { s.playsLike = p.yards }
        return s
    }

    /// Sends the current state to the Live Activity while a round is on (throttled inside the controller),
    /// and keeps GPS running behind the Lock Screen only for as long as the round lasts.
    func refreshLiveActivity() {
        guard playing, !paused else { return }
        // 10 minutes in the background without use or a shot (owner, 2026-12-20): GPS stops, so the blue indicator by
        // the Lock Screen clock goes, and the Lock Screen card ends. Both come back when the app is opened again.
        if liveActivity.isIdle {
            liveActivity.show(liveActivityState, label: RoundActivityAttributes.label(for: roundType))   // ends it
            if !gpsParked {
                gpsParked = true
                location.keepRunningInBackground(false)
                location.stop()
            }
            return
        }
        if gpsParked {
            gpsParked = false
            location.start()
        }
        location.keepRunningInBackground(true)
        liveActivity.show(liveActivityState, label: RoundActivityAttributes.label(for: roundType))
    }
    /// Background GPS was stopped after 10 minutes without use (refreshLiveActivity).
    @ObservationIgnored private var gpsParked = false

    // MARK: Idle rounds

    static let lastScoreKey = "roundLastScoreAt"
    /// A round with no new score for this long is ended (owner, 2026-12-13; the server closes it the same way).
    static let idleLimit: TimeInterval = 2 * 3600

    /// Ends a round left untouched for 2 hours: no score since it started, or since the last score.
    /// A score entered later on the website or Watch reopens it on the server.
    func endIdleRoundIfNeeded(now: Date = .now) async {
        guard playing, !paused else { return }
        let d = UserDefaults.standard
        guard let last = (d.object(forKey: Self.lastScoreKey) as? Date) ?? (d.object(forKey: "roundStartedAt") as? Date),
              now.timeIntervalSince(last) >= Self.idleLimit else { return }
        await finishRound()
        message = "Your round was ended after 2 hours without a new score. Your scores are saved."
    }

    /// Yardage changes as you walk; check every 5 s (the controller sends ~every 10 yds or 15 s).
    func liveActivityLoop() async {
        var tick = 0
        while !Task.isCancelled {
            if tick % 12 == 0 { await endIdleRoundIfNeeded() }   // every minute
            tick += 1
            refreshLiveActivity()
            try? await Task.sleep(for: .seconds(5))
        }
    }

    // MARK: Lightning

    func lightningLoop() async {
        // No permission prompt here: it is asked when a round starts (see startRound).
        lightningNotifier.attach()
        while !Task.isCancelled {
            // The course has patchy coverage; every tick is a chance to flush scores that didn't send.
            await syncPendingScores()
            if let r = try? await api.lightning(), r.ok {
                lightningAlert = LightningRule.alert(from: r.strikes ?? [])
                lightningCheckedAt = .now
                if let event = lightningNotifier.update(lightningAlert) { buzz(event) }
                widgets.publish(wind: wind, lightning: lightningAlert)
                refreshLiveActivity()
            }
            try? await Task.sleep(for: .seconds(30))
        }
    }

    private func buzz(_ event: LightningWatcher.Event) {
        let haptic = UINotificationFeedbackGenerator()
        haptic.notificationOccurred(event == .allClear ? .success : .warning)
    }

    // MARK: Watch

    func pushToWatch() {
        sync.send(SyncState(token: api.tokens.read(), tee: tee, roundPlayerId: round?.roundPlayer.id,
                            roundId: round?.round.id, currentHole: currentHole, scores: scores,
                            clubPicks: shots.isEmpty ? nil : shots.values.flatMap(\.clubPicks)))
        sendWatchAccount()
        // Everything the Watch hears about (hole, scores, round start/finish, sign-in) the widgets show too.
        publishWidgets()
    }

    // MARK: Widgets

    /// The round in progress, last round and account for the Home / Lock Screen widgets (reloads only on change).
    func publishWidgets() {
        let r: WidgetRound? = playing
            ? WidgetRound(hole: hole.number, par: hole.par, label: RoundActivityAttributes.label(for: roundType),
                          strokes: totalStrokes, toPar: totalStrokes - parForScoredHoles, holesScored: scores.count,
                          holeBearing: Geo.bearing(hole.tee(tee).coordinate, hole.green), updated: .now)
            : nil
        widgets.publish(round: r, last: lastFinishedRound.flatMap { WidgetLastRound($0, course: course) },
                        account: user.map { WidgetAccount(userId: $0.id, name: $0.displayName) },
                        keepAccount: api.isSignedIn)
    }
}
