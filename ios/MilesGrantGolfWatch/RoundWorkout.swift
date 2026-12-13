import Foundation
import HealthKit
import Observation
import WatchKit

/// A round of golf as a Watch workout (HKWorkoutSession, activity type golf, outdoor) with an
/// HKLiveWorkoutBuilder. While it runs the app keeps running with the wrist down, so GPS yardages,
/// shot marks and swing counting carry on, and heart rate, calories and steps go to Health. Ending it
/// saves a golf workout in the Health and Fitness apps. Nothing here is sent to the Miles Grant server.
@MainActor
@Observable
final class RoundWorkout: NSObject {
    static let shared = RoundWorkout()

    enum Phase: Equatable { case idle, starting, running, paused, ending }

    private(set) var phase: Phase = .idle
    private(set) var startDate: Date?
    private(set) var heartRate: Double?
    private(set) var activeCalories: Double = 0
    private(set) var steps: Double = 0
    /// Last problem starting or saving (shown under the Start button).
    private(set) var problem: String?

    var isActive: Bool { phase == .running || phase == .paused || phase == .starting }

    /// Called when a workout starts or ends (WatchModel runs swing detection with it).
    var onActiveChange: (@MainActor (Bool) -> Void)?

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static let configuration: HKWorkoutConfiguration = {
        let c = HKWorkoutConfiguration()
        c.activityType = .golf
        c.locationType = .outdoor
        return c
    }()

    private let shareTypes: Set<HKSampleType> = [
        HKObjectType.workoutType(),
        HKQuantityType(.activeEnergyBurned),
        HKQuantityType(.basalEnergyBurned),
        HKQuantityType(.distanceWalkingRunning),
        HKQuantityType(.heartRate),
        HKQuantityType(.stepCount),
    ]
    private let readTypes: Set<HKObjectType> = [
        HKQuantityType(.activeEnergyBurned),
        HKQuantityType(.heartRate),
        HKQuantityType(.stepCount),
        HKQuantityType(.distanceWalkingRunning),
        HKObjectType.activitySummaryType(),
    ]

    // MARK: Start / end

    /// Starts the round workout. Asks for Health access first if it was never asked; otherwise the
    /// session starts right away (the Action button's StartWorkoutIntent has 30 seconds to do this).
    func start() async {
        guard !isActive, Self.isAvailable else { return }
        problem = nil
        phase = .starting
        if store.authorizationStatus(for: HKObjectType.workoutType()) == .notDetermined {
            await requestAuthorization()
        }
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: Self.configuration)
            attach(session)
            let now = Date()
            session.startActivity(with: now)
            startDate = now
            // Apple's order for the Action button: session first, then authorization, then collection.
            await requestAuthorization()
            try await builder?.beginCollection(at: now)
            phase = .running
            onActiveChange?(true)
            await donateActionButtonIntent()
        } catch {
            problem = "Couldn't start the workout."
            session?.end()
            reset()
        }
    }

    /// Ends the session; the workout is saved to Health once the session reports it has ended.
    func end() {
        guard let session, isActive else { return }
        phase = .ending
        session.end()
    }

    /// Throw the workout away without saving it (an automatic round start the golfer undid).
    func discard() {
        guard let session, isActive else { return }
        discarding = true
        phase = .ending
        session.end()
    }
    private var discarding = false

    func pause() { if phase == .running { session?.pause() } }
    func resume() { if phase == .paused { session?.resume() } }

    /// After the app crashed or was killed mid-round, the system relaunches it with the workout still
    /// going; pick it back up (WKApplicationDelegate.handleActiveWorkoutRecovery).
    func recover() async {
        guard session == nil, let session = try? await store.recoverActiveWorkoutSession() else { return }
        attach(session)
        startDate = session.startDate ?? builder?.startDate ?? .now
        phase = session.state == .paused ? .paused : .running
        onActiveChange?(true)
        await donateActionButtonIntent()
    }

    func requestAuthorization() async {
        try? await store.requestAuthorization(toShare: shareTypes, read: readTypes)
    }

    /// Whether Apple's Health prompt for the workout is still to come.
    func needsAuthorization() async -> Bool {
        guard Self.isAvailable else { return false }
        let status = try? await store.statusForAuthorizationRequest(toShare: shareTypes, read: readTypes)
        return status == .shouldRequest
    }

    /// Whether saving the golf workout is allowed (Health only tells about sharing, not reading).
    var isWorkoutAllowed: Bool { store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized }
    var wasWorkoutDeclined: Bool { store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingDenied }

    private func attach(_ session: HKWorkoutSession) {
        let builder = session.associatedWorkoutBuilder()
        let source = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: Self.configuration)
        // Golf's default set may leave out steps; collect them explicitly.
        source.enableCollection(for: HKQuantityType(.stepCount), predicate: nil)
        builder.dataSource = source
        session.delegate = self
        builder.delegate = self
        self.session = session
        self.builder = builder
    }

    /// During the workout, the Ultra's Action button runs MarkShotIntent (the "next action").
    private func donateActionButtonIntent() async {
        _ = try? await StartGolfRoundIntent().donate(result: .result(actionButtonIntent: MarkShotIntent()))
    }

    private func finish(at date: Date) async {
        guard let builder else { reset(); return }
        if discarding {
            discarding = false
            builder.discardWorkout()
            reset()
            return
        }
        do {
            try await builder.endCollection(at: date)
            _ = try await builder.finishWorkout()
            WKInterfaceDevice.current().play(.success)
        } catch {
            problem = "Couldn't save the workout to Health."
        }
        reset()
    }

    private func reset() {
        let wasActive = phase != .idle
        session = nil; builder = nil
        phase = .idle; startDate = nil
        heartRate = nil; activeCalories = 0; steps = 0
        if wasActive { onActiveChange?(false) }
    }

    fileprivate func sessionChanged(to state: HKWorkoutSessionState, date: Date) {
        switch state {
        case .running: if phase == .paused { phase = .running }
        case .paused: if phase == .running { phase = .paused }
        case .ended: Task { await finish(at: date) }
        default: break
        }
    }

    fileprivate func refreshStats() {
        guard let builder else { return }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        if let hr = builder.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity() {
            heartRate = hr.doubleValue(for: bpm)
        }
        if let kcal = builder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity() {
            activeCalories = kcal.doubleValue(for: .kilocalorie())
        }
        if let s = builder.statistics(for: HKQuantityType(.stepCount))?.sumQuantity() {
            steps = s.doubleValue(for: .count())
        }
    }

    #if DEBUG
    /// `-watchWorkoutDemo YES`: show a running round workout for layout screenshots (no HealthKit).
    func applyDemo() {
        phase = .running
        startDate = Date().addingTimeInterval(-(1 * 3600 + 23 * 60 + 9))
        heartRate = 104; activeCalories = 412; steps = 6230
    }
    #endif
}

extension RoundWorkout: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in self.sessionChanged(to: toState, date: date) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.problem = "The workout stopped: \(error.localizedDescription)" }
    }
}

extension RoundWorkout: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        Task { @MainActor in self.refreshStats() }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
