import Foundation

/// Simulator-only launch-argument stub: emits a TLS confirmation challenge until the real
/// certificate pin is persisted, then delegates the normal ubus flow to the demo transport.
struct CertificateChallengeTransport: UbusTransport {
    private let pinnedSHA256: String?
    private let demo = DemoTransport()
    private let fingerprint = "AA:BB:CC:DD:EE:FF"

    init(pinnedSHA256: String?) { self.pinnedSHA256 = pinnedSHA256 }

    var certificateSHA256: String? { fingerprint }
    var certificateNeedsConfirmation: Bool { pinnedSHA256 == nil }

    func send(_ body: Data) async throws -> Data {
        guard pinnedSHA256 == fingerprint else {
            throw UbusError.certificateTrust(fingerprint: fingerprint, detail: "Test certificate requires confirmation")
        }
        return try await demo.send(body)
    }
}
