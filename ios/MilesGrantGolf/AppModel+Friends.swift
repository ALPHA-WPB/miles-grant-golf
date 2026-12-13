import Foundation
import MGGKit

/// Playing a round together (owner, list 4 item 12): join by a round's code; the shared card refreshes every 15 s.
extension AppModel {
    /// Joins a friend's round by its code. Returns a sentence for the screen.
    func joinRound(code: String) async -> String {
        guard user != nil else { return "Sign in on the Me tab first, so your scores go on the shared card." }
        if playing && !scores.isEmpty && round?.round.join_code?.uppercased() != code.uppercased() {
            return "Finish or end your own round first, then join your friend's."
        }
        do {
            let r = try await api.joinRound(code: code, tee: tee.databaseValue)
            if !playing { beginRound(type: .open, startingHole: currentHole) }
            round = r
            watch.phoneStartedRound(hole: currentHole, roundPlayerId: r.roundPlayer.id)
            saveRound()
            pushToWatch()
            refreshLiveActivity()
            await refreshSharedCard()
            OpeningSound.play("cup_rattle", volume: 0.7)
            return "You're in. Everyone's scores show on the scorecard."
        } catch {
            return (error as? APIError)?.message ?? NetworkProblem(error).message
        }
    }

    func refreshSharedCard() async {
        guard playing, user != nil, let id = round?.round.id else { sharedCard = nil; return }
        if let c = try? await api.roundCard(id: id) { sharedCard = c }
    }

    func sharedCardLoop() async {
        while !Task.isCancelled {
            await refreshSharedCard()
            try? await Task.sleep(for: .seconds(15))
        }
    }
}
