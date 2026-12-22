import XCTest

@MainActor
final class MockOpenWRTUITests: XCTestCase {
    func testRealHTTPSCertificateRequiresConfirmationThenPinsAndConnects() {
        guard let httpsURL = ProcessInfo.processInfo.environment["WOYDO_MOCK_HTTPS_URL"] else {
            XCTFail("Run through the HTTPS mock harness (WOYDO_MOCK_HTTPS_URL is missing)")
            return
        }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-https-url", httpsURL, "-app.language", "en"]
        app.launch()

        let connect = app.buttons["Connect to router"]
        XCTAssertTrue(connect.waitForExistence(timeout: 8))
        connect.tap()
        let certificateFailure = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "WY-107")).firstMatch
        XCTAssertTrue(certificateFailure.waitForExistence(timeout: 10), "An unconfirmed self-signed certificate must produce the certificate error")
        XCTAssertFalse(app.buttons["Router"].exists, "An unconfirmed self-signed certificate must not connect")

        let trustOption = app.buttons["Trust self-signed TLS"]
        XCTAssertTrue(trustOption.waitForExistence(timeout: 5))
        trustOption.tap()
        connect.tap()

        let alert = app.alerts["Untrusted router certificate"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "The real TLS challenge should request explicit confirmation")
        guard let expectedFingerprint = ProcessInfo.processInfo.environment["WOYDO_MOCK_HTTPS_FINGERPRINT"] else {
            XCTFail("Run through the HTTPS mock harness (WOYDO_MOCK_HTTPS_FINGERPRINT is missing)")
            return
        }
        let fingerprint = alert.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", expectedFingerprint)).firstMatch
        XCTAssertTrue(fingerprint.exists, "Confirmation must show the exact SHA-256 fingerprint of the generated HTTPS mock certificate")
        alert.buttons["Trust this certificate"].tap()

        XCTAssertTrue(app.buttons["Router"].waitForExistence(timeout: 15), "The pinned HTTPS retry should authenticate against the mock")
        XCTAssertTrue(app.buttons["Devices"].exists)
    }

    func testRealHTTPTransportConnectsToLocalMock() async throws {
        let app = try await launchConnectedMock()
        XCTAssertTrue(app.buttons["Router"].exists)
        XCTAssertTrue(app.buttons["Devices"].exists)
    }

    func testBackupExportShowsBothConfirmationsAndCanBeCancelled() async throws {
        let app = try await launchConnectedMock()
        let backupCallsBefore = try await mockCallCount("woydo.backup")
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Export archive"].exists, "Backup export belongs in Settings, not the Router screen")
        settings.tap()

        let export = navigateToBackup(app)
        export.tap()
        let archiveConfirmation = app.buttons["Create archive"]
        XCTAssertTrue(archiveConfirmation.waitForExistence(timeout: 5))
        archiveConfirmation.tap()

        let httpConfirmation = app.alerts["Export over HTTP"].buttons["Send archive unencrypted"]
        XCTAssertTrue(httpConfirmation.waitForExistence(timeout: 5))
        app.alerts["Export over HTTP"].buttons["Cancel"].tap()
        let dialogDismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: app.alerts["Export over HTTP"]
        )
        XCTAssertEqual(XCTWaiter.wait(for: [dialogDismissed], timeout: 3), .completed)
        XCTAssertTrue(export.waitForExistence(timeout: 5))

        let backupCallsAfter = try await mockCallCount("woydo.backup")
        XCTAssertEqual(backupCallsAfter, backupCallsBefore, "Cancelling confirmation must not request the backup archive")
    }

    func testMockBackupRequestOpensExporterAndCanBeCancelledWithoutSaving() async throws {
        let app = try await launchConnectedMock()
        let backupCallsBefore = try await mockCallCount("woydo.backup")
        app.buttons["Settings"].tap()

        let export = navigateToBackup(app)
        export.tap()
        let archiveConfirmation = app.buttons["Create archive"]
        XCTAssertTrue(archiveConfirmation.waitForExistence(timeout: 5))
        archiveConfirmation.tap()

        let httpAlert = app.alerts["Export over HTTP"]
        let sendArchive = httpAlert.buttons["Send archive unencrypted"]
        XCTAssertTrue(sendArchive.waitForExistence(timeout: 5))
        sendArchive.tap()

        let saveButton = app.buttons["Save"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 10), "A successful mock backup should present the system file exporter")
        let backupCalls = try await mockCallCount("woydo.backup")
        XCTAssertEqual(backupCalls, backupCallsBefore + 1, "The exporter must be backed by this test's real mock HTTP backup request")

        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.exists, "Cancel the exporter without choosing a destination or saving a file")
        cancel.tap()
        XCTAssertTrue(export.waitForExistence(timeout: 5))
    }

    func testMockTunnelToggleAndPBRBindingReachTheService() async throws {
        let app = try await launchConnectedMock()
        app.buttons["Networks"].tap()
        let tunnelSection = app.segmentedControls.buttons["Tunnels"]
        XCTAssertTrue(tunnelSection.waitForExistence(timeout: 5))
        tunnelSection.tap()

        let enabled = app.switches.matching(identifier: "Enabled").firstMatch
        XCTAssertTrue(enabled.waitForExistence(timeout: 8))
        enabled.tap()
        let tunnelUpdated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: enabled)
        XCTAssertEqual(XCTWaiter.wait(for: [tunnelUpdated], timeout: 8), .completed)
        let tunnelCalls = try await mockCallCount("woydo.tunnel_set")
        XCTAssertGreaterThan(tunnelCalls, 0)

        app.buttons["Devices"].tap()
        // The row subtitle prefers IP addresses to MACs; desktop-2 is the DHCP fixture client.
        let firstClient = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "desktop-2")).firstMatch
        XCTAssertTrue(firstClient.waitForExistence(timeout: 8))
        firstClient.tap()
        let policyButton = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Exit policy")).firstMatch
        XCTAssertTrue(policyButton.waitForExistence(timeout: 8))
        policyButton.tap()
        let nlPolicy = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "awg-nl")).firstMatch
        XCTAssertTrue(nlPolicy.waitForExistence(timeout: 8))
        let bindCallsBefore = try await mockCallCount("woydo.bind")
        nlPolicy.tap()
        XCTAssertFalse(app.alerts.firstMatch.exists, "Selecting a policy should apply without a confirmation dialog")
        let assign = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Assign")).firstMatch
        XCTAssertFalse(assign.exists, "Policy selection should not require a separate Assign confirmation")
        let updatedPolicy = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Exit policy, nl")).firstMatch
        XCTAssertTrue(updatedPolicy.waitForExistence(timeout: 8), "The selected client should show the newly assigned nl policy")
        let bindCalls = try await mockCallCount("woydo.bind")
        XCTAssertGreaterThan(bindCalls, bindCallsBefore, "Selecting the policy must send a binding request to the mock router")
    }

    private func mockCallCount(_ name: String) async throws -> Int {
        let mockURL = try XCTUnwrap(ProcessInfo.processInfo.environment["WOYDO_MOCK_URL"])
        let callsURL = URL(string: mockURL + "__mock__/calls")!
        let (data, _) = try await URLSession.shared.data(from: callsURL)
        let calls = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Int])
        return calls[name] ?? 0
    }

    private func navigateToBackup(_ app: XCUIApplication) -> XCUIElement {
        let export = app.buttons["Export archive"]
        XCTAssertTrue(export.waitForExistence(timeout: 8), "The backup action should be available from Settings")
        for _ in 0..<8 where !export.isHittable { app.swipeUp() }
        XCTAssertTrue(export.isHittable, "The Settings backup action should be reachable by scrolling")
        return export
    }

    private func launchConnectedMock() async throws -> XCUIApplication {
        guard let url = ProcessInfo.processInfo.environment["WOYDO_MOCK_URL"] else {
            XCTFail("Run through the mock OpenWrt harness (WOYDO_MOCK_URL is missing)")
            throw NSError(domain: "MockOpenWRTUITests", code: 1)
        }
        try await resetMock(at: url)
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-http-url", url, "-app.language", "en"]
        app.launch()

        let connect = app.buttons["Connect to router"]
        XCTAssertTrue(connect.waitForExistence(timeout: 8))
        connect.tap()
        XCTAssertTrue(app.buttons["Router"].waitForExistence(timeout: 15))
        return app
    }

    private func resetMock(at baseURL: String) async throws {
        guard let url = URL(string: "__mock__/reset", relativeTo: URL(string: baseURL))?.absoluteURL else {
            XCTFail("WOYDO_MOCK_URL is not a valid URL")
            throw NSError(domain: "MockOpenWRTUITests", code: 2)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Bool],
              body["ok"] == true else {
            XCTFail("Mock reset failed: expected HTTP 200 and {\"ok\":true}")
            throw NSError(domain: "MockOpenWRTUITests", code: 3)
        }
    }
}
