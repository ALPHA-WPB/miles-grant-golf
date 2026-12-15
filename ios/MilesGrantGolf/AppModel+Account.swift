import UIKit
import Security
import LocalAuthentication
import MGGKit

extension AppModel {
    static var appVersion: String? {
        let i = Bundle.main.infoDictionary
        guard let v = i?["CFBundleShortVersionString"] as? String else { return nil }
        return (i?["CFBundleVersion"] as? String).map { "\(v) (\($0))" } ?? v
    }
    static var osVersion: String { "iOS \(UIDevice.current.systemVersion)" }

    /// Anonymous id for guest play counts and guest pin requests (never linked to a person).
    static var deviceId: String {
        let d = UserDefaults.standard
        if let id = d.string(forKey: "guestDeviceId") { return id }
        let id = UUID().uuidString
        d.set(id, forKey: "guestDeviceId")
        return id
    }

    func guestPing(_ event: String, hole: Int?) async {
        await api.guestPing(deviceId: Self.deviceId, event: event, hole: hole, appVersion: Self.appVersion, osVersion: Self.osVersion)
    }

    /// Strokes plus putts and the phone's measured shots for one hole.
    func uploadHole(_ hole: Int, roundPlayerId rp: String, strokes: Int) async throws {
        let shotList = (phoneShots[hole] ?? []).map { ShotUpload(from: $0.from, to: $0.to, yards: $0.yards, club: $0.club?.label) }
        _ = try await api.saveScore(roundPlayerId: rp, hole: hole, strokes: strokes, putts: putts[hole],
                                    shots: shotList.isEmpty ? nil : shotList)
    }

    /// A guest who signs in mid-round: make the round on the server now and upload every hole so far.
    func attachRoundAfterSignIn() async {
        guard user != nil, playing, round == nil else { return }
        do {
            round = try await api.createRound(tee: tee, type: roundType)
            watch.phoneStartedRound(hole: currentHole, roundPlayerId: round?.roundPlayer.id)
            unsyncedHoles = Set(scores.keys)
            saveRound()
            await syncPendingScores()
            if unsyncedHoles.isEmpty, !scores.isEmpty { message = "Signed in. This round is now saved to your account." }
        } catch {
            message = NetworkProblem(error).message
        }
    }

    /// After an email + password sign-in (the client has stored the token).
    func passwordSignedIn(email: String, password: String) async {
        PasswordVault.save(email: email, password: password)
        await refreshUser()
        NotificationCenter.default.post(name: .mggSignedIn, object: nil)
        await attachRoundAfterSignIn()
        pushToWatch()
        await sendPushToken()
    }
}

/// Email + password kept in the Keychain behind Face ID / Touch ID, only to sign back in after a sign-out.
/// (Signed-in golfers stay signed in; this never unlocks anything else.)
enum PasswordVault {
    private static let service = "golf.milesgrant.password"

    static var savedEmail: String? { UserDefaults.standard.string(forKey: "vaultEmail") }

    static var biometryName: String? {
        let c = LAContext()
        guard c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        return c.biometryType == .faceID ? "Face ID" : c.biometryType == .touchID ? "Touch ID" : c.biometryType == .opticID ? "Optic ID" : nil
    }

    static func save(email: String, password: String) {
        guard biometryName != nil,
              let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil) else { return }
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(base as CFDictionary)
        var q = base
        q[kSecAttrAccount as String] = email
        q[kSecValueData as String] = Data(password.utf8)
        q[kSecAttrAccessControl as String] = access
        if SecItemAdd(q as CFDictionary, nil) == errSecSuccess { UserDefaults.standard.set(email, forKey: "vaultEmail") }
    }

    /// Asks for Face ID / Touch ID, then returns the saved email and password.
    static func read() async -> (email: String, password: String)? {
        guard let email = savedEmail else { return nil }
        let ctx = LAContext()
        guard (try? await ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Sign in to MG GOLF")) == true else { return nil }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: email, kSecReturnData as String: true,
                                kSecUseAuthenticationContext as String: ctx]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
              let pw = String(data: d, encoding: .utf8) else { return nil }
        return (email, pw)
    }

    static func clear() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "vaultEmail")
    }
}
