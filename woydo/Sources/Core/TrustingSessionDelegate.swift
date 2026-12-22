import CryptoKit
import Foundation
import Security
import Synchronization

/// Applies system TLS validation unless this router's exact self-signed leaf was explicitly pinned.
final class TrustingSessionDelegate: NSObject, URLSessionDelegate, Sendable {
    enum PinDecision: Equatable {
        case usePinnedCertificate
        case rejectChangedCertificate
        case useDefaultHandling
    }

    private let leaf = Mutex<String?>(nil)
    private let confirmation = Mutex(false)
    private let expectedHost: String
    private let pinnedSHA256: String?

    init(expectedHost: String, pinnedSHA256: String?) {
        self.expectedHost = expectedHost
        self.pinnedSHA256 = pinnedSHA256
    }

    var leafSHA256: String? { leaf.withLock { $0 } }
    var certificateNeedsConfirmation: Bool { confirmation.withLock { $0 } }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust
        else { return (.performDefaultHandling, nil) }

        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let certificate = chain.first else { return (.performDefaultHandling, nil) }
        let fingerprint = SHA256.hash(data: SecCertificateCopyData(certificate) as Data)
            .map { String(format: "%02X", $0) }.joined(separator: ":")
        leaf.withLock { $0 = fingerprint }

        // A pin is scoped to the normalized router host and grants only this leaf certificate.
        let isSelfSignedLeaf = chain.count == 1 &&
            (SecCertificateCopyNormalizedIssuerSequence(certificate) as Data? ==
             SecCertificateCopyNormalizedSubjectSequence(certificate) as Data?)
        switch Self.pinDecision(
            host: challenge.protectionSpace.host,
            expectedHost: expectedHost,
            fingerprint: fingerprint,
            pin: pinnedSHA256,
            isSelfSignedLeaf: isSelfSignedLeaf
        ) {
        case .rejectChangedCertificate:
            confirmation.withLock { $0 = isSelfSignedLeaf }
            return (.cancelAuthenticationChallenge, nil)
        case .useDefaultHandling:
            if isSelfSignedLeaf, SecTrustEvaluateWithError(trust, nil) == false {
                confirmation.withLock { $0 = true }
            }
            return (.performDefaultHandling, nil)
        case .usePinnedCertificate:
            break
        }

        SecTrustSetPolicies(trust, SecPolicyCreateBasicX509())
        SecTrustSetAnchorCertificates(trust, [certificate] as CFArray)
        SecTrustSetAnchorCertificatesOnly(trust, true)
        guard SecTrustEvaluateWithError(trust, nil) else { return (.performDefaultHandling, nil) }
        return (.useCredential, URLCredential(trust: trust))
    }

    static func pinDecision(
        host: String,
        expectedHost: String,
        fingerprint: String,
        pin: String?,
        isSelfSignedLeaf: Bool
    ) -> PinDecision {
        guard host.caseInsensitiveCompare(expectedHost) == .orderedSame else {
            return .useDefaultHandling
        }
        if let pin, pin != fingerprint { return .rejectChangedCertificate }
        guard isSelfSignedLeaf, pin == fingerprint else { return .useDefaultHandling }
        return .usePinnedCertificate
    }

}
