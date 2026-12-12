import Foundation
import Observation
import MGGKit

/// The iPhone's side of the Watch sync (MGGKit `SyncedState` / `WatchSync`): Watch settings and club distances (set
/// here), the round (started/ended on either device), the current hole, every hole's card (strokes, putts, penalties,
/// fairway, green in regulation; newest edit wins) and the shots. The phone posts strokes to the server when the Watch
/// can't; posted holes are marked in the shared state so the two never double-post.
@MainActor
@Observable
final class WatchBridge {
    static let shared = WatchBridge()

    private(set) var state: SyncedState
    weak var link: PhoneSync?

    /// The Watch started a round (automatically on the 1st/10th tee, or from its Round page).
    var onRoundStarted: ((Int) -> Void)?
    /// The Watch ended the round.
    var onRoundEnded: (() -> Void)?
    /// The Watch moved to another hole.
    var onHole: ((Int) -> Void)?
    /// A hole's card changed on the Watch.
    var onCard: ((HoleCard) -> Void)?
    /// The Watch's shots changed.
    var onShots: ((MGGKit.ShotLog) -> Void)?

    private static let key = "phoneWatchState.v1"

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.key), let s = try? JSONDecoder().decode(SyncedState.self, from: d) {
            state = s
        } else {
            state = SyncedState()
        }
    }

    var settings: WatchSettings { state.settings }
    var clubs: ClubDistances { state.clubs }

    // MARK: Settings (Settings > Watch, Club distances)

    func updateSettings(_ change: (inout WatchSettings) -> Void) {
        var s = state.settings
        change(&s)
        s.editedAt = .now
        state.settings = s
        save(); send(queued: false)
    }

    func updateClubs(_ change: (inout ClubDistances) -> Void) {
        var c = state.clubs
        change(&c)
        c.editedAt = .now
        state.clubs = c
        save(); send(queued: false)
    }

    func resetClubs() { updateClubs { $0 = ClubDistances(editedAt: .now) } }

    // MARK: From the phone's round

    func setToken(_ token: String?, tee: TeeKind) {
        guard state.token != token || state.tee != tee else { return }
        state.token = token; state.tee = tee
        send(queued: false)
    }

    /// The phone started a round (and, when signed in, created it on the server).
    func phoneStartedRound(hole: Int, roundPlayerId: String?) {
        if state.round?.isActive != true { _ = state.startRound(hole: hole) }
        state.setRoundPlayerId(roundPlayerId)
        save(); send(queued: true)
    }

    func phoneEndedRound() {
        guard state.round?.isActive == true else { return }
        state.endRound()
        save(); send(queued: true)
    }

    func phoneHole(_ n: Int) {
        guard n != state.currentHole else { return }
        state.setHole(n)
        save(); send(queued: false)
    }

    /// A score entered on the phone. Keeps the Watch's putts/penalties/fairway/GIR for the hole unless given.
    func phoneScore(hole: Int, strokes: Int, putts: Int?) {
        let old = state.cards.cards[hole]
        guard old?.strokes != strokes || (putts != nil && old?.putts != putts) else { return }
        state.setCard(HoleCard(hole: hole, strokes: strokes, putts: putts ?? old?.putts, penalties: old?.penalties ?? 0,
                               fairwayHit: old?.fairwayHit, greenInRegulation: old?.greenInRegulation, editedAt: .now))
        save(); send(queued: true)
    }

    /// The phone posted a hole's strokes to the server.
    func phonePosted(roundPlayerId: String, hole: Int, strokes: Int) {
        state.cards.markPosted(roundPlayerId: roundPlayerId, hole: hole, strokes: strokes)
        save(); send(queued: false)
    }

    /// Whether this hole's strokes are already on the server (posted by either device).
    func isPosted(roundPlayerId: String?, hole: Int) -> Bool {
        state.cards.isPosted(roundPlayerId: roundPlayerId, hole: hole)
    }

    func card(_ hole: Int) -> HoleCard? { state.cards.cards[hole] }

    // MARK: From the Watch

    func receive(_ m: WatchSync) {
        let before = state.cards.cards
        let ch = state.merge(m)
        guard !ch.isEmpty else { return }
        save()
        if ch.contains(.roundStarted), let r = state.round { onRoundStarted?(r.startHole) }
        if ch.contains(.hole) { onHole?(state.currentHole) }
        if ch.contains(.cards) {
            for (h, c) in state.cards.cards where before[h] != c { onCard?(c) }
        }
        if ch.contains(.shots) { onShots?(state.shots) }
        if ch.contains(.roundEnded) { onRoundEnded?() }
    }

    // MARK: Plumbing

    func send(queued: Bool) {
        link?.send(state.message(from: .phone), queued: queued)
    }

    private func save() {
        if let d = try? JSONEncoder().encode(state) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
}
