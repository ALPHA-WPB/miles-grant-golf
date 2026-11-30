import Foundation
import Observation
import UIKit
import MGGKit

/// Everything the iPhone screens share: course (with today's pins), the signed-in golfer, the round
/// in progress, scores, lightning and GPS.
@MainActor
@Observable
final class AppModel {
    let api = APIClient()
    let location = LocationTracker()
    let sync = PhoneSync()
    let lightningNotifier = LightningNotifier()

    var course = Course.bundled()
    var user: User?
    var currentHole = 1 { didSet { pushToWatch() } }
    var tee: TeeKind = TeeKind(rawValue: UserDefaults.standard.string(forKey: "tee") ?? "") ?? .mens {
        didSet { UserDefaults.standard.set(tee.rawValue, forKey: "tee"); pushToWatch() }
    }

    var round: CreateRoundResponse?
    var scores: [Int: Int] = [:]
    /// Holes whose score is saved on this phone but not yet accepted by the server (spotty coverage on
    /// the course). Retried automatically; shown to the golfer so they know nothing is lost.
    var unsyncedHoles: Set<Int> = []
    var lightningAlert: LightningRule.Alert?
    var lightningCheckedAt: Date?
    /// Current wind at the course (drawn as moving lines on the hole map).
    var wind: Wind?
    var message: String?

    var hole: Hole { course.hole(currentHole) ?? course.holes[0] }

    /// Front/middle/back from where you're standing when on the course, otherwise from your tee.
    var yardages: GreenYardages {
        let spot = location.isOnCourse ? location.coordinate! : hole.tee(tee).coordinate
        return course.yardages(from: spot, to: hole)
    }

    var totalStrokes: Int { scores.values.reduce(0, +) }
    var parForScoredHoles: Int { scores.keys.compactMap { course.hole($0)?.par }.reduce(0, +) }

    func start() async {
        location.start()
        sync.onWatchScore = { [weak self] s in Task { await self?.setScore(hole: s.hole, strokes: s.strokes) } }
        sync.activate()
        restoreRound()
        async let pins: Void = refreshPins()
        async let me: Void = refreshUser()
        _ = await (pins, me)
        pushToWatch()
        async let wind: Void = windLoop()
        await lightningLoop()
        _ = await wind
    }

    /// Wind every 10 minutes (Open-Meteo updates about every 15).
    func windLoop() async {
        while !Task.isCancelled {
            if let w = try? await Wind.fetch() { wind = w }
            try? await Task.sleep(for: .seconds(600))
        }
    }

    // MARK: Account

    func refreshUser() async {
        guard api.isSignedIn else { user = nil; return }
        user = try? await api.me()
    }

    func signedIn(callback: URL) async {
        if api.completeSignIn(callback: callback) {
            await refreshUser()
            pushToWatch()
        } else {
            message = "Sign-in didn't finish. Please try again."
        }
    }

    func signOut() async {
        await api.signOut()
        user = nil
        pushToWatch()
    }

    // MARK: Pins

    func refreshPins() async {
        if let pins = try? await api.pins() { course.apply(pins: pins) }
    }

    // MARK: Round & scoring

    func startRound(type: RoundType) async {
        scores = [:]
        unsyncedHoles = []
        currentHole = type == .back9 ? 10 : 1
        if user != nil {
            do { round = try await api.createRound(tee: tee, type: type) } catch {
                // Score on the phone anyway; the round just won't be saved to the account.
                message = NetworkProblem(error) == .offline
                    ? "You're offline, so this round is kept on this phone only. Yardages and scoring work as normal."
                    : NetworkProblem(error).message
            }
        } else {
            round = nil
        }
        saveRound()
        pushToWatch()
        // Lightning alerts matter once you're playing, so this is when we ask to send them.
        await lightningNotifier.requestPermission()
    }

    func setScore(hole: Int, strokes: Int) async {
        scores[hole] = strokes
        unsyncedHoles.insert(hole)
        saveRound()
        pushToWatch()
        guard let rp = round?.roundPlayer.id else { unsyncedHoles.remove(hole); return }
        do {
            _ = try await api.saveScore(roundPlayerId: rp, hole: hole, strokes: strokes)
            unsyncedHoles.remove(hole)
            saveRound()
        } catch {
            message = "Saved on this phone; will retry when back online."
        }
    }

    /// Re-sends any scores that didn't reach the server earlier. Safe to call often; it's a no-op when
    /// everything is in sync or there's no account round to save into.
    func syncPendingScores() async {
        guard !unsyncedHoles.isEmpty, let rp = round?.roundPlayer.id else { return }
        for hole in unsyncedHoles.sorted() {
            guard let strokes = scores[hole] else { unsyncedHoles.remove(hole); continue }
            do {
                _ = try await api.saveScore(roundPlayerId: rp, hole: hole, strokes: strokes)
                unsyncedHoles.remove(hole)
            } catch {
                break // still offline; try again on the next pass
            }
        }
        saveRound()
    }

    func finishRound() async {
        if let r = round?.round {
            let type = RoundType.classify(playedHoles: scores.keys)
            // Upload anything that failed earlier before closing the round.
            if let rp = round?.roundPlayer.id {
                for (h, s) in scores { _ = try? await api.saveScore(roundPlayerId: rp, hole: h, strokes: s) }
                unsyncedHoles = []
            }
            do { try await api.finalizeRound(id: r.id, type: type) } catch { message = NetworkProblem(error).message }
        }
        round = nil
        scores = [:]
        unsyncedHoles = []
        saveRound()
        pushToWatch()
    }

    private struct Saved: Codable {
        var round: CreateRoundResponse?
        var scores: [Int: Int]
        var hole: Int
        var unsynced: [Int]?
    }

    private func saveRound() {
        let data = try? JSONEncoder().encode(Saved(round: round, scores: scores, hole: currentHole,
                                                   unsynced: Array(unsyncedHoles)))
        UserDefaults.standard.set(data, forKey: "round")
    }

    private func restoreRound() {
        guard let data = UserDefaults.standard.data(forKey: "round"),
              let s = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        round = s.round; scores = s.scores; currentHole = s.hole
        unsyncedHoles = Set(s.unsynced ?? [])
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
                            roundId: round?.round.id, currentHole: currentHole, scores: scores))
    }
}
