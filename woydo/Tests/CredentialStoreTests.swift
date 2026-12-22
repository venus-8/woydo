import Foundation
import Security
import Testing

@testable import woydo

@Suite(.serialized) struct CredentialStoreTests {
    @Test @MainActor func manualLoginPersistsPasswordAndFreshStartupReconnectsWithIt() async throws {
        let login = SavedLogin(address: "credential-test-\(UUID().uuidString).example", https: true, username: "operator")
        let defaults = UserDefaults.standard
        let priorAddress = defaults.string(forKey: "login.address")
        let priorHTTPS = defaults.object(forKey: "login.https")
        let priorUsername = defaults.string(forKey: "login.username")
        defer {
            CredentialStore.deletePassword(for: login)
            Self.restore(defaults, address: priorAddress, https: priorHTTPS, username: priorUsername)
        }

        let manualRecorder = LoginRecorder()
        let manual = AppModel(
            options: LaunchOptions(arguments: []),
            transportFactory: { _, _ in CredentialTestTransport(recorder: manualRecorder) }
        )
        manual.address = login.address
        manual.https = login.https
        manual.username = login.username
        manual.password = "synthetic-router-password"
        await manual.logIn()
        #expect(manual.phase == .ready)
        #expect(manualRecorder.passwords() == ["synthetic-router-password"])
        #expect(CredentialStore.savedLogin() == login)

        let startupRecorder = LoginRecorder()
        let freshLaunch = AppModel(
            options: LaunchOptions(arguments: []),
            transportFactory: { _, _ in CredentialTestTransport(recorder: startupRecorder) }
        )
        await freshLaunch.start()
        #expect(freshLaunch.phase == .ready)
        #expect(freshLaunch.address == login.address)
        #expect(startupRecorder.passwords() == ["synthetic-router-password"])
    }

    @Test @MainActor func certificateTrustRetryReadsOnlyMatchingSavedPasswordAndUsesAcceptedPin() async throws {
        let login = SavedLogin(address: "trust-test-\(UUID().uuidString).example", https: true, username: "root")
        let normalized = try AddressNormalizer.normalize(login.address, https: login.https)
        let pinKey = "tls.pin.\(normalized.hostPort.lowercased())"
        let defaults = UserDefaults.standard
        let priorAddress = defaults.string(forKey: "login.address")
        let priorHTTPS = defaults.object(forKey: "login.https")
        let priorUsername = defaults.string(forKey: "login.username")
        let priorPin = defaults.string(forKey: pinKey)
        defer {
            CredentialStore.deletePassword(for: login)
            Self.restore(defaults, address: priorAddress, https: priorHTTPS, username: priorUsername)
            if let priorPin { defaults.set(priorPin, forKey: pinKey) } else { defaults.removeObject(forKey: pinKey) }
        }

        #expect(CredentialStore.saveLogin(login, password: "synthetic-router-password"))
        let recorder = LoginRecorder()
        let model = AppModel(
            options: LaunchOptions(arguments: []),
            transportFactory: { _, pin in
                recorder.recordPin(pin)
                return CredentialTestTransport(recorder: recorder)
            }
        )
        model.address = login.address
        model.https = login.https
        model.username = login.username
        model.pendingCertificateTrust = (normalized.hostPort, "AA:BB")
        await model.trustPendingCertificate((normalized.hostPort, "AA:BB"))

        #expect(model.phase == .ready)
        #expect(recorder.passwords() == ["synthetic-router-password"])
        #expect(recorder.pins() == ["AA:BB"])

        let unrelatedRecorder = LoginRecorder()
        let unrelated = AppModel(
            options: LaunchOptions(arguments: []),
            transportFactory: { _, _ in CredentialTestTransport(recorder: unrelatedRecorder) }
        )
        unrelated.address = "different-\(UUID().uuidString).example"
        unrelated.username = "root"
        await unrelated.trustPendingCertificate((normalized.hostPort, "CC:DD"))
        #expect(unrelatedRecorder.passwords().isEmpty)
    }

    @Test @MainActor func logoutForgetsOnlyItsScopedCredential() throws {
        let login = SavedLogin(address: "delete-test-\(UUID().uuidString).example", https: false, username: "root")
        let other = SavedLogin(address: "unrelated-\(UUID().uuidString).example", https: false, username: "root")
        let defaults = UserDefaults.standard
        let priorAddress = defaults.string(forKey: "login.address")
        let priorHTTPS = defaults.object(forKey: "login.https")
        let priorUsername = defaults.string(forKey: "login.username")
        defer {
            CredentialStore.deletePassword(for: login)
            CredentialStore.deletePassword(for: other)
            Self.restore(defaults, address: priorAddress, https: priorHTTPS, username: priorUsername)
        }

        #expect(CredentialStore.saveLogin(login, password: "synthetic-router-password"))
        #expect(CredentialStore.saveLogin(other, password: "synthetic-other-password"))
        #expect(try CredentialStore.password(for: login) == "synthetic-router-password")
        #expect(try CredentialStore.password(for: other) == "synthetic-other-password")
        let model = AppModel(
            options: LaunchOptions(arguments: []),
            logoutCredentialCleanup: { CredentialStore.deletePassword(for: login) }
        )
        model.phase = .ready
        model.logOut()
        #expect(model.phase == .loggedOut)
        #expect(try CredentialStore.password(for: login) == nil)
        #expect(try CredentialStore.password(for: other) == "synthetic-other-password")
    }

    @Test func credentialBindingIncludesAddressProtocolAndUsername() {
        let base = SavedLogin(address: "192.0.2.10", https: true, username: "root")
        #expect(CredentialStore.credentialAccount(for: base) != CredentialStore.credentialAccount(for: SavedLogin(address: "192.0.2.11", https: true, username: "root")))
        #expect(CredentialStore.credentialAccount(for: base) != CredentialStore.credentialAccount(for: SavedLogin(address: "192.0.2.10", https: false, username: "root")))
        #expect(CredentialStore.credentialAccount(for: base) != CredentialStore.credentialAccount(for: SavedLogin(address: "192.0.2.10", https: true, username: "operator")))
    }

    private static func restore(
        _ defaults: UserDefaults,
        address: String?,
        https: Any?,
        username: String?
    ) {
        if let address { defaults.set(address, forKey: "login.address") } else { defaults.removeObject(forKey: "login.address") }
        if let https { defaults.set(https, forKey: "login.https") } else { defaults.removeObject(forKey: "login.https") }
        if let username { defaults.set(username, forKey: "login.username") } else { defaults.removeObject(forKey: "login.username") }
    }
}

@MainActor private final class LoginRecorder {
    private var submittedPasswords: [String] = []
    private var submittedPins: [String?] = []

    func recordPassword(_ password: String) { submittedPasswords.append(password) }
    func recordPin(_ pin: String?) { submittedPins.append(pin) }
    func passwords() -> [String] { submittedPasswords }
    func pins() -> [String?] { submittedPins }
}

private actor CredentialTestTransport: UbusTransport {
    private let recorder: LoginRecorder
    nonisolated let certificateSHA256: String? = nil

    init(recorder: LoginRecorder) { self.recorder = recorder }

    func send(_ body: Data) async throws -> Data {
        let request = try JSONSerialization.jsonObject(with: body) as! [String: Any]
        let id = request["id"] as! Int
        let params = request["params"] as! [Any]
        if params[2] as? String == "login" {
            let args = params[3] as! [String: Any]
            await recorder.recordPassword(args["password"] as! String)
            return Data("{\"jsonrpc\":\"2.0\",\"id\":\(id),\"result\":[0,{\"ubus_rpc_session\":\"synthetic-session\"}]}".utf8)
        }
        return Data("{\"jsonrpc\":\"2.0\",\"id\":\(id),\"error\":{\"code\":-32000,\"message\":\"synthetic stop\"}}".utf8)
    }
}
