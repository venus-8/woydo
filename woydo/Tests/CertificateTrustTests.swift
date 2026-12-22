import Foundation
import Testing

@testable import woydo

@Suite struct CertificateTrustTests {
    @Test func defaultRejectsUnpinnedSelfSignedCertificate() {
        #expect(TrustingSessionDelegate.pinDecision(
            host: "192.0.2.1", expectedHost: "192.0.2.1", fingerprint: "AA", pin: nil, isSelfSignedLeaf: true
        ) == .useDefaultHandling)
    }

    @Test func explicitMatchingPinAllowsSelfSignedCertificate() {
        #expect(TrustingSessionDelegate.pinDecision(
            host: "192.0.2.1", expectedHost: "192.0.2.1", fingerprint: "AA", pin: "AA", isSelfSignedLeaf: true
        ) == .usePinnedCertificate)
    }

    @Test func changedCertificateIsRejectedForReconfirmation() {
        #expect(TrustingSessionDelegate.pinDecision(
            host: "192.0.2.1", expectedHost: "192.0.2.1", fingerprint: "BB", pin: "AA", isSelfSignedLeaf: true
        ) == .rejectChangedCertificate)
    }

    @Test func changedCertificateIsRejectedEvenWhenNewLeafIsNotSelfSigned() {
        #expect(TrustingSessionDelegate.pinDecision(
            host: "192.0.2.1", expectedHost: "192.0.2.1", fingerprint: "BB", pin: "AA", isSelfSignedLeaf: false
        ) == .rejectChangedCertificate)
    }

    @Test func pinCannotBeUsedForAnotherRouterOrCertificateType() {
        #expect(TrustingSessionDelegate.pinDecision(
            host: "192.0.2.2", expectedHost: "192.0.2.1", fingerprint: "AA", pin: "AA", isSelfSignedLeaf: true
        ) == .useDefaultHandling)
        #expect(TrustingSessionDelegate.pinDecision(
            host: "192.0.2.1", expectedHost: "192.0.2.1", fingerprint: "AA", pin: "AA", isSelfSignedLeaf: false
        ) == .useDefaultHandling)
    }

    @Test @MainActor func trustConfirmationUsesSnapshotAfterAlertDismisses() async {
        let router = "trust-dismissal-regression.example:443"
        let key = "tls.pin.\(router)"
        let defaults = UserDefaults.standard
        let previousPin = defaults.string(forKey: key)
        defer {
            if let previousPin { defaults.set(previousPin, forKey: key) }
            else { defaults.removeObject(forKey: key) }
        }

        let model = AppModel()
        model.pendingCertificateTrust = (router, "AA:BB")
        let captured = model.pendingCertificateTrust!
        model.pendingCertificateTrust = nil
        let confirmation = Task { @MainActor in
            model.persistCertificateTrust(captured)
        }
        await confirmation.value

        #expect(CredentialStore.pinnedCertificate(for: router) == "AA:BB")
    }

    @Test func certificatePinsAreIsolatedByRouter() {
        let routerA = "192.0.2.1:443"
        let routerB = "192.0.2.2:443"
        CredentialStore.pinCertificate("AA", for: routerA)
        defer {
            UserDefaults.standard.removeObject(forKey: "tls.pin.\(routerA)")
            UserDefaults.standard.removeObject(forKey: "tls.pin.\(routerB)")
        }
        #expect(CredentialStore.pinnedCertificate(for: routerA) == "AA")
        #expect(CredentialStore.pinnedCertificate(for: routerB) == nil)
    }

    @Test @MainActor func failureMessageUsesCurrentLanguageAndKeepsRawDetail() {
        let defaults = UserDefaults.standard
        let previousLanguage = defaults.string(forKey: "app.language")
        defer {
            if let previousLanguage { defaults.set(previousLanguage, forKey: "app.language") }
            else { defaults.removeObject(forKey: "app.language") }
        }

        let failure = AppModel.Failure(UbusError.network(.serverCertificateUntrusted))
        defaults.set("ru", forKey: "app.language")
        let russianMessage = failure.message
        defaults.set("en", forKey: "app.language")

        #expect(failure.message != russianMessage)
        #expect(failure.raw == "NSURLErrorDomain -1202")
    }

}
