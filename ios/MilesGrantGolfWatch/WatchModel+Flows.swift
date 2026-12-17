import Foundation
import WatchKit
import CoreLocation
import CoreMotion
import AVFoundation
import UserNotifications
import MGGKit

// MARK: 8-second return to the main screen (A9)

extension WatchModel {
    /// A tap, swipe or Crown turn somewhere: the 8 seconds start over.
    func touch() { autoReturn.touch(at: .now) }

    /// A row in the hole picker: go to that hole (tells the iPhone, like the Round page's arrows) and close the list.
    func chooseHole(_ n: Int) {
        setHole(n, by: .manual)
        holePickerOpen = false
        touch()
        voice.noteInteraction()
    }

    func autoReturnLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            // No fixes for a while counts as a weak signal too.
            handleWeakGPS(weakGPS.tick(at: .now, armed: weakGPSArmed))
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "watchDemo") { continue }   // screenshots hold still
            #endif
            let onMain = page == .main && cardHole == nil && !holePickerOpen
            guard autoReturn.isDue(at: .now, onMain: onMain, exempt: permissionScreen != nil) else { continue }
            if holePickerOpen {
                holePickerOpen = false
            } else if let n = cardHole {
                cardTimedOut(n)
            } else {
                page = .main
            }
            touch()
        }
    }

    /// The end-of-hole card was left alone: keep the score as shown and say so on the main screen ("Hole 7: 5 saved").
    /// It can be changed later on the iPhone.
    func cardTimedOut(_ n: Int) {
        let d = cardDraft ?? defaultDraft(for: n)
        saveCard(hole: n, strokes: d.strokes, putts: d.putts, penalties: d.penalties, fairwayHit: d.fairway, gir: d.gir)
        show(Toast(text: "Hole \(n): \(d.strokes) saved", detail: "Change it on your iPhone", kind: .info,
                   until: .now.addingTimeInterval(5)))
        WKInterfaceDevice.current().play(.click)
    }

    /// What the card shows first: the saved card, else the auto count, else par.
    func defaultDraft(for n: Int) -> CardDraft {
        if let c = sync.cards.cards[n] {
            return CardDraft(hole: n, strokes: c.strokes, putts: c.putts ?? 0, penalties: c.penalties, fairway: c.fairwayHit,
                             gir: c.greenInRegulation)
        }
        if let g = guess(for: n) {
            return CardDraft(hole: n, strokes: g.strokes, putts: g.putts, penalties: g.penalties, fairway: g.fairwayHit,
                             gir: g.greenInRegulation)
        }
        return CardDraft(hole: n, strokes: course.hole(n)?.par ?? 4, putts: 0, penalties: 0, fairway: nil, gir: nil)
    }
}

// MARK: Permission explainers (A12)

/// What Apple has been told so far, per permission (never shows a prompt).
enum PermissionStatus {
    static func isUndetermined(_ p: WatchPermission) -> Bool {
        switch p {
        case .location: CLLocationManager().authorizationStatus == .notDetermined
        case .motion: CMMotionActivityManager.authorizationStatus() == .notDetermined
        case .microphone: AVAudioApplication.shared.recordPermission == .undetermined
        case .health, .notifications: false   // asked asynchronously; see `undetermined()`
        }
    }

    static func state(_ p: WatchPermission) async -> PermissionState {
        switch p {
        case .location:
            switch CLLocationManager().authorizationStatus {
            case .notDetermined: return .notAsked
            case .denied, .restricted: return .declined
            default: return .granted
            }
        case .motion:
            switch CMMotionActivityManager.authorizationStatus() {
            case .notDetermined: return .notAsked
            case .denied, .restricted: return .declined
            default: return .granted
            }
        case .microphone:
            switch AVAudioApplication.shared.recordPermission {
            case .undetermined: return .notAsked
            case .denied: return .declined
            default: return .granted
            }
        case .health:
            let w = await RoundWorkout.shared
            if await w.needsAuthorization() { return .notAsked }
            if await w.wasWorkoutDeclined { return .declined }
            return .granted
        case .notifications:
            switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
            case .notDetermined: return .notAsked
            case .denied: return .declined
            default: return .granted
            }
        }
    }
}

extension WatchModel {
    /// Shows the explainer for each of `wanted` that Apple hasn't asked about yet, one at a time, each followed by
    /// Apple's own prompt. Returns once they're all answered.
    func explain(_ wanted: [WatchPermission]) async {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "watchDemo") { return }
        #endif
        var undetermined: Set<WatchPermission> = []
        for p in wanted where await PermissionStatus.state(p) == .notAsked { undetermined.insert(p) }
        var plan = PermissionPlan(undetermined: undetermined, settings: settings)
        guard !plan.isDone else { return }
        permissionPlan = plan
        while let p = plan.current {
            permissionScreen = p
            WKInterfaceDevice.current().play(.notification)
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in permissionDone = c }
            plan.answered()
            permissionPlan = plan
        }
        permissionScreen = nil
        permissionPlan = nil
        refreshPermissionStates()
    }

    /// The explainer's only button: straight on to Apple's prompt; the next screen comes once it's answered.
    func permissionContinue() {
        guard let p = permissionScreen else { return }
        Task {
            await requestSystemPermission(p)
            permissionDone?.resume()
            permissionDone = nil
        }
    }

    private func requestSystemPermission(_ p: WatchPermission) async {
        switch p {
        case .location:
            let m = CLLocationManager()
            m.requestWhenInUseAuthorization()
            // The answer comes to a delegate; waiting for the status to change is enough here.
            for _ in 0..<600 where m.authorizationStatus == .notDetermined { try? await Task.sleep(for: .milliseconds(200)) }
        case .health:
            await workout.requestAuthorization()
        case .motion:
            // The activity query is what asks for Motion & Fitness.
            let manager = CMMotionActivityManager()
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                manager.queryActivityStarting(from: .now.addingTimeInterval(-60), to: .now, to: .main) { _, _ in c.resume() }
            }
        case .microphone:
            _ = await StrikeListener.requestPermission()
        case .notifications:
            _ = await LightningNotifier().requestPermission()
        }
    }

    /// Sends the current answers to the iPhone (its Watch settings say "Declined" with a way to Settings).
    func refreshPermissionStates() {
        Task {
            var states: [String: PermissionState] = [:]
            for p in WatchPermission.allCases { states[p.rawValue] = await PermissionStatus.state(p) }
            guard states != sync.permissions else { return }
            sync.permissions = states
            save(); send(queued: false)
        }
    }
}

// MARK: Swing-triggered microphone (A12)

extension WatchModel {
    /// The live motion saw a full backswing start: open the microphone for this swing only.
    func backswingStarted(at uptime: Double) {
        guard roundActive, settings.microphone, StrikeListener.isAllowed, !play.movement.isMoving, !play.movement.inCart
        else { return }
        guard micWindow.backswing(at: uptime) else { return }
        strike.open()
        micGeneration += 1
        let gen = micGeneration
        Task {
            try? await Task.sleep(for: .seconds(MicWindow.maxOpen))
            // Nothing came of it (no swing found): close anyway.
            if micGeneration == gen, micWindow.isOpen { closeMicrophone() }
        }
    }

    /// Closes the microphone and erases what it heard.
    func closeMicrophone() {
        micWindow.close()
        strike.close()
    }
}
