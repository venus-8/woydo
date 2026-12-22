import XCTest

@MainActor
final class LoginAndMainScreensUITests: XCTestCase {
    func testCertificateTrustRequiresExplicitConfirmationAndOpensApp() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-certificate", "-app.language", "en"]
        app.launch()

        let tlsTrust = app.buttons["Trust self-signed TLS"]
        XCTAssertTrue(tlsTrust.waitForExistence(timeout: 5))
        tlsTrust.tap()
        app.buttons["Connect to router"].tap()

        let alert = app.alerts["Untrusted router certificate"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "AA:BB:CC:DD:EE:FF")).firstMatch.exists)
        XCTAssertTrue(alert.buttons["Cancel"].exists)
        XCTAssertTrue(alert.buttons["Trust this certificate"].exists)

        alert.buttons["Trust this certificate"].tap()
        XCTAssertTrue(app.buttons["Router"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Devices"].exists)
        XCTAssertTrue(app.buttons["Networks"].exists)
    }

    func testCertificateChallengeCanBeCancelled() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-certificate", "-app.language", "en"]
        app.launch()
        let tlsTrust = app.buttons["Trust self-signed TLS"]
        XCTAssertTrue(tlsTrust.waitForExistence(timeout: 5))
        tlsTrust.tap()
        app.buttons["Connect to router"].tap()

        let alert = app.alerts["Untrusted router certificate"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()

        XCTAssertTrue(app.buttons["Connect to router"].exists)
        XCTAssertFalse(app.buttons["Devices"].exists)
    }

    func testDemoMainScreensAreReachable() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demo-tab", "clients", "-app.language", "en"]
        app.launch()

        let router = app.buttons["Router"]
        let clients = app.buttons["Devices"]
        let networks = app.buttons["Networks"]
        let settings = app.buttons["Settings"]
        XCTAssertTrue(clients.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Router"].exists)

        router.tap()
        XCTAssertTrue(app.staticTexts["Router"].waitForExistence(timeout: 5))
        clients.tap()
        XCTAssertTrue(app.staticTexts["Router"].waitForExistence(timeout: 5))
        networks.tap()
        XCTAssertTrue(app.staticTexts["Wi-Fi"].waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 5))
    }

    func testDemoRouterActionsOpenMonitorAndStorage() {
        let app = launchDemo(tab: "router")
        let monitor = app.buttons["Monitor"]
        XCTAssertTrue(monitor.waitForExistence(timeout: 8))
        monitor.tap()
        XCTAssertTrue(app.staticTexts["Monitor"].waitForExistence(timeout: 5))
        app.buttons["Back"].tap()
        app.buttons["Storage"].tap()
        XCTAssertTrue(app.staticTexts["Storage"].waitForExistence(timeout: 5))
        app.buttons["Back"].tap()
        XCTAssertTrue(app.buttons["Devices"].exists)
    }

    func testDemoNetworkSectionsAndTunnelSettingsAreReachable() {
        let app = launchDemo(tab: "tunnels")
        XCTAssertTrue(app.staticTexts["VPN tunnels"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout: 5))
        let settings = app.buttons.matching(NSPredicate(format: "label == %@", "Tunnel settings")).firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Tunnel settings")).firstMatch.waitForExistence(timeout: 5))
        app.buttons["Back"].tap()
        let sections = app.segmentedControls.firstMatch
        XCTAssertTrue(sections.exists)
        sections.buttons["Policies"].tap()
        XCTAssertTrue(app.staticTexts["Routing policies"].waitForExistence(timeout: 5))
        sections.buttons["Wi-Fi"].tap()
        XCTAssertTrue(app.staticTexts["Wi-Fi"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["wifi-a"].exists)
    }

    func testDemoClientDetailAndTypePicker() {
        let app = launchDemo(tab: "clients")
        XCTAssertTrue(app.staticTexts["Devices and policies"].waitForExistence(timeout: 8))
        let search = app.textFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("phone")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.exists)
        keyboard.buttons["Return"].tap()
        let keyboardDismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: keyboard)
        XCTAssertEqual(XCTWaiter.wait(for: [keyboardDismissed], timeout: 5), .completed)
        let client = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "phone")).firstMatch
        XCTAssertTrue(client.waitForExistence(timeout: 5))
        client.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@", "Copy")).firstMatch.exists)
        let typePicker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Device type,")).firstMatch
        XCTAssertTrue(typePicker.waitForExistence(timeout: 5))
        typePicker.tap()
        XCTAssertTrue(app.buttons["Automatic"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["client.type.option.phone"].exists)
        app.buttons["client.type.close"].tap()
    }

    func testDemoSettingsAndBackupAvailability() {
        let app = launchDemo(tab: "settings")
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Rename router"].exists)

        let backupTitle = app.staticTexts["Router configuration backup"]
        let backupMessage = app.staticTexts["Router backups are unavailable in demo mode."]
        let scrollView = app.scrollViews.firstMatch
        for _ in 0..<5 where !backupTitle.exists {
            scrollView.swipeUp()
        }
        XCTAssertTrue(backupTitle.waitForExistence(timeout: 5))
        XCTAssertTrue(backupMessage.exists)
    }

    func testDemoPolicyPickerExpandsInlineAndShowsDescriptions() {
        let app = launchDemo(tab: "clients")
        let policyPill = app.buttons["client.policy.02:00:00:00:00:04"]
        XCTAssertTrue(policyPill.waitForExistence(timeout: 8))
        policyPill.tap()
        XCTAssertTrue(app.buttons["client.policy.option.none"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No tunnel"].exists)
        XCTAssertTrue(app.staticTexts["awg-nl · nl"].exists)
        policyPill.tap()
        XCTAssertFalse(app.buttons["client.policy.option.none"].exists)
    }

    func testDemoPolicyMenuAppliesWANSelectionImmediately() {
        let app = launchDemo(tab: "clients")
        let policyPill = app.buttons["client.policy.02:00:00:00:00:04"]
        XCTAssertTrue(policyPill.waitForExistence(timeout: 8))

        policyPill.tap()
        let directPolicy = app.buttons["client.policy.option.none"]
        XCTAssertTrue(directPolicy.waitForExistence(timeout: 5))
        directPolicy.tap()

        let directPill = app.buttons["client.policy.02:00:00:00:00:04"]
        let directLabel = NSPredicate(format: "label CONTAINS %@", "Direct connection (WAN)")
        expectation(for: directLabel, evaluatedWith: directPill)
        waitForExpectations(timeout: 8)
        XCTAssertTrue(directPill.label.contains("No tunnel"))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testDemoPolicyMenuOutsideTapDismissesAndListRemainsScrollable() {
        let app = launchDemo(tab: "clients")
        let policyPill = app.buttons["client.policy.02:00:00:00:00:04"]
        XCTAssertTrue(policyPill.waitForExistence(timeout: 8))
        policyPill.tap()
        let directPolicy = app.buttons["client.policy.option.none"]
        XCTAssertTrue(directPolicy.waitForExistence(timeout: 5))

        // The search field is outside the popup; its tap must focus it and dismiss the popup.
        let search = app.textFields.firstMatch
        XCTAssertTrue(search.exists)
        search.tap()
        XCTAssertTrue(search.isHittable)
        XCTAssertFalse(directPolicy.exists)
        let list = app.scrollViews.firstMatch
        list.swipeUp()
        XCTAssertTrue(search.exists)
    }

    func testDemoPolicyDropdownLowerWANOptionIsHittableInListAndDetail() {
        let listApp = launchDemo(tab: "clients")
        let listTrigger = listApp.buttons["client.policy.02:00:00:00:00:04"]
        XCTAssertTrue(listTrigger.waitForExistence(timeout: 8))
        listTrigger.tap()
        let listWAN = listApp.buttons["client.policy.option.none"]
        XCTAssertTrue(listWAN.waitForExistence(timeout: 5))
        XCTAssertTrue(listWAN.isHittable)
        listWAN.tap()
        XCTAssertFalse(listApp.buttons["client.policy.option.none"].exists)

        let detailApp = XCUIApplication()
        detailApp.launchArguments = ["-demo", "-demo-detail", "02:00:00:00:00:04", "-app.language", "en"]
        detailApp.launch()
        let detailTrigger = detailApp.buttons["client.detail.policy"]
        XCTAssertTrue(detailTrigger.waitForExistence(timeout: 8))
        detailTrigger.tap()
        let detailWAN = detailApp.buttons["client.policy.option.none"]
        XCTAssertTrue(detailWAN.waitForExistence(timeout: 5))
        XCTAssertTrue(detailWAN.isHittable)
        detailWAN.tap()
        XCTAssertFalse(detailApp.buttons["client.policy.option.none"].exists)
    }

    func testDemoPolicyMenuAppliesSelectionImmediately() {
        let app = launchDemo(tab: "clients")
        let policyPill = app.buttons["client.policy.02:00:00:00:00:04"]
        XCTAssertTrue(policyPill.waitForExistence(timeout: 8))

        policyPill.tap()
        let newPolicy = app.buttons["client.policy.option.nl"]
        XCTAssertTrue(newPolicy.waitForExistence(timeout: 5))
        newPolicy.tap()

        let updatedPill = app.buttons["client.policy.02:00:00:00:00:04"]
        let updatedLabel = NSPredicate(format: "label CONTAINS %@", "nl")
        expectation(for: updatedLabel, evaluatedWith: updatedPill)
        waitForExpectations(timeout: 8)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testDemoClientRenameAndInlinePolicyMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demo-detail", "02:00:00:00:00:04", "-app.language", "en"]
        app.launch()
        XCTAssertTrue(app.buttons["Rename device"].waitForExistence(timeout: 8))
        app.buttons["Rename device"].tap()
        XCTAssertTrue(app.staticTexts["Rename device"].waitForExistence(timeout: 5))
        let renameField = app.textFields["Name"]
        XCTAssertTrue(renameField.exists)
        app.buttons["Cancel"].tap()
        let renameSheetDismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: renameField
        )
        XCTAssertEqual(XCTWaiter.wait(for: [renameSheetDismissed], timeout: 5), .completed)

        let policy = app.buttons["client.detail.policy"]
        XCTAssertTrue(policy.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Wi-Fi · wifi-a"].exists)
        XCTAssertTrue(app.staticTexts["Channel 44"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "link-local")).firstMatch.exists)
        policy.tap()
        XCTAssertTrue(app.buttons["client.policy.option.nl"].waitForExistence(timeout: 5))
        app.buttons["client.policy.option.nl"].tap()
        XCTAssertFalse(app.alerts.firstMatch.exists)

        let selectedPolicy = NSPredicate(format: "label CONTAINS[c] %@", "nl")
        expectation(for: selectedPolicy, evaluatedWith: policy)
        waitForExpectations(timeout: 8)

        app.buttons["Local IPv6 · ULA, link-local (2)"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "value == %@", "fd00:db8::2004")).firstMatch.waitForExistence(timeout: 5))
    }

    func testDemoLoginPasswordVisibility() async throws {
        let mockURL = try XCTUnwrap(ProcessInfo.processInfo.environment["WOYDO_MOCK_URL"])
        try await resetMock(at: mockURL)
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-http-url", mockURL, "-app.language", "en"]
        app.launch()
        let password = app.secureTextFields.firstMatch
        XCTAssertTrue(password.waitForExistence(timeout: 8))
        let maskedPassword = try XCTUnwrap(password.value as? String)
        XCTAssertNotEqual(maskedPassword, "synthetic")
        XCTAssertTrue(maskedPassword.allSatisfy { $0 == "•" })
        app.buttons["Show password"].tap()
        let visiblePassword = app.textFields.matching(NSPredicate(format: "value == %@", "synthetic")).firstMatch
        XCTAssertTrue(visiblePassword.exists)
        let hidePassword = app.buttons["Hide password"]
        XCTAssertTrue(hidePassword.isHittable)
        hidePassword.tap()
        XCTAssertTrue(app.buttons["Show password"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(visiblePassword.exists)
    }

    func testDemoLoginProtocolControls() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo-login", "-app.language", "en"]
        app.launch()
        XCTAssertTrue(app.buttons["Trust self-signed TLS"].waitForExistence(timeout: 8))
        let http = app.buttons["HTTP"]
        XCTAssertTrue(http.isHittable)
        http.tap()
        XCTAssertFalse(app.buttons["Trust self-signed TLS"].exists)
        let https = app.buttons["HTTPS"]
        XCTAssertTrue(https.isHittable)
        https.tap()
        XCTAssertTrue(app.buttons["Trust self-signed TLS"].exists)
    }

    func testDemoNetworkPortsScreenShowsRouterInventory() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demo-screen", "ports", "-app.language", "en"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Ports"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["br-home"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["lan1"].exists)
    }

    private func launchDemo(tab: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demo-tab", tab, "-app.language", "en"]
        app.launch()
        return app
    }

    private func resetMock(at baseURL: String) async throws {
        guard let url = URL(string: "__mock__/reset", relativeTo: URL(string: baseURL))?.absoluteURL else {
            XCTFail("WOYDO_MOCK_URL is not a valid URL")
            throw NSError(domain: "LoginAndMainScreensUITests", code: 1)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Bool],
              body["ok"] == true else {
            XCTFail("Mock reset failed: expected HTTP 200 and {\"ok\":true}")
            throw NSError(domain: "LoginAndMainScreensUITests", code: 2)
        }
    }
}
