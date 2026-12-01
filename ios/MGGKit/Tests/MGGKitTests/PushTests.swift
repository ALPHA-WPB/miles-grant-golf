import Testing
import Foundation
@testable import MGGKit

@Test func pushTokenHex() {
    #expect(PushToken.hex(Data([0x00, 0xab, 0x10, 0xff])) == "00ab10ff")
}

@Test func lightningEventKeysMatchTheWorker() {
    let t = Date(timeIntervalSince1970: 1_800_000_000)
    func a(_ mi: Double) -> LightningRule.Alert { .init(lastStrike: t, miles: mi, bearing: 0, count: 1) }
    // worker/push.js eventKey(): started, closer-1 (under 10 mi), closer-2 (under 5 mi), allClear
    #expect(LightningWatcher.Event.started(a(15)).key == "started")
    #expect(LightningWatcher.Event.closer(a(9)).key == "closer-1")
    #expect(LightningWatcher.Event.closer(a(4)).key == "closer-2")
    #expect(LightningWatcher.Event.allClear.key == "allClear")
}

@Test func dedupeShowsEachMomentOnce() {
    var d = LightningDedupe()
    let t = Date(timeIntervalSince1970: 1_800_000_000)
    let first = d.shouldShow("started", at: t)
    let repeatFromOtherSource = d.shouldShow("started", at: t.addingTimeInterval(60))
    let closer = d.shouldShow("closer-1", at: t.addingTimeInterval(120))
    let nextStorm = d.shouldShow("started", at: t.addingTimeInterval(16 * 60))
    #expect(first)
    #expect(!repeatFromOtherSource)
    #expect(closer)
    #expect(nextStorm)
}

@Test func pushPayloadKey() {
    let payload: [AnyHashable: Any] = ["aps": ["alert": ["title": "x"]], "mgg": ["type": "lightning", "event": "closer-2", "seq": 3]]
    #expect(LightningDedupe.key(fromPush: payload) == "closer-2")
    #expect(LightningDedupe.key(fromPush: ["aps": [:]]) == nil)
    #expect(LightningDedupe.key(fromPush: ["mgg": ["type": "other", "event": "started"]]) == nil)
}

@Test func localAlertsDeferToServerPushInTheBackground() {
    #expect(LightningNotifier.shouldPostLocal(serverPushActive: false, appIsActive: false))
    #expect(LightningNotifier.shouldPostLocal(serverPushActive: false, appIsActive: true))
    #expect(LightningNotifier.shouldPostLocal(serverPushActive: true, appIsActive: true))
    #expect(!LightningNotifier.shouldPostLocal(serverPushActive: true, appIsActive: false))
}

@Test func pushEnvironmentRawValuesMatchTheWorker() {
    #expect(PushEnvironment.sandbox.rawValue == "sandbox")
    #expect(PushEnvironment.production.rawValue == "production")
}
