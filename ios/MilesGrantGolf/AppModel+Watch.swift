import Foundation
import MGGKit

/// The phone's half of the Watch sync (`WatchBridge`): the round, the hole, every hole's card and the shots go both
/// ways; the sign-in token and tee go to the Watch. Posting to the server is shared, so a hole the Watch already
/// posted isn't posted again from here.
extension AppModel {
    var watch: WatchBridge { WatchBridge.shared }

    /// Called once at launch, before the Watch session activates.
    func connectWatch() {
        let w = watch
        w.link = sync
        sync.onWatchSync = { m in WatchBridge.shared.receive(m) }
        // The Watch asks for this when its own GPS is poor at "Tap before swing" / "Tap at ball".
        sync.currentLocation = { [weak self] in
            guard let l = self?.location, let c = l.coordinate, let a = l.accuracyMeters, let t = l.fixTime else { return nil }
            return SpotSample(coordinate: c, accuracy: a, time: t)
        }
        w.onRoundStarted = { [weak self] hole in
            guard let self, !self.playing else { return }
            // Open round, same as a round started on the phone: a Watch start on hole 10+ used to make a Back 9
            // round that hid holes 1-9 (owner, 2026-12-23).
            Task { await self.startRound(type: .open, startingHole: hole) }
        }
        w.onRoundEnded = { [weak self] in
            guard let self, self.playing else { return }
            Task { await self.finishRound() }
        }
        w.onHole = { [weak self] n in
            guard let self, (1...18).contains(n), self.currentHole != n else { return }
            self.goToHole(n)
        }
        w.onCard = { [weak self] c in
            guard let self, c.strokes > 0 else { return }
            // Take the Watch's putts first so setScore doesn't send the phone's older putts back.
            if let p = c.putts { self.putts[c.hole] = p }
            if self.scores[c.hole] != c.strokes {
                Task { await self.setScore(hole: c.hole, strokes: c.strokes) }
            } else {
                self.saveRound()
            }
        }
        w.onShots = { [weak self] log in
            guard let self else { return }
            for (hole, list) in log.holes { self.receiveShots(WatchShots(hole: hole, shots: list)) }
        }
    }

    /// Sign-in token and tee for the Watch (it posts scores itself when the phone is away).
    func sendWatchAccount() {
        watch.setToken(api.tokens.read(), tee: tee)
    }

    /// Whether the Watch already put this hole's strokes on the server.
    func watchPosted(hole: Int, roundPlayerId rp: String) -> Bool {
        watch.isPosted(roundPlayerId: rp, hole: hole)
    }
}
