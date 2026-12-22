import Foundation

/// Launch arguments. `-demo` serves the bundled fixtures; the others pick what the demo shows first,
/// so the simulator can be driven without tapping.
///   -demo                     fixtures instead of the network
///   -demo-login               start on the login screen (default in demo: also the login screen)
///   -demo-tab router|clients|tunnels|policies  skip login and open this tab
///   -demo-tab monitor or -demo-screen storage  open the new screens
///   -demo-policy-picker  open the policy sheet for the first demo client
///   -demo-tunnel-settings <id>  open read-only tunnel settings
///   -demo-group network|policy  initial Clients grouping
///   -demo-detail <mac>        open this client's detail
struct LaunchOptions: Equatable, Sendable {
    var demo = false
    var tab: AppTab?
    var networkSection: String?
    var group: ClientGrouping?
    var detailMAC: String?
    var screen: String?
    var policyPicker = false
    var tunnelSettings: String?
    var uiTestCertificate = false
    var uiTestHTTPURL: String?
    var uiTestHTTPSURL: String?

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        demo = arguments.contains("-demo")
        uiTestCertificate = arguments.contains("-ui-test-certificate")
        if let index = arguments.firstIndex(of: "-ui-test-http-url"), arguments.indices.contains(index + 1) {
            uiTestHTTPURL = arguments[index + 1]
        }
        if let index = arguments.firstIndex(of: "-ui-test-https-url"), arguments.indices.contains(index + 1) {
            uiTestHTTPSURL = arguments[index + 1]
        }
        guard demo else { return }
        let tabName = value(after: "-demo-tab")
        if tabName == "tunnels" || tabName == "policies" {
            tab = .networks
            networkSection = tabName
        } else {
            tab = tabName.flatMap { AppTab(rawValue: $0) }
        }
        group = value(after: "-demo-group").flatMap { ClientGrouping(rawValue: $0) }
        detailMAC = value(after: "-demo-detail")?.lowercased()
        screen = value(after: "-demo-screen") ?? (value(after: "-demo-tab") == "monitor" ? "monitor" : nil)
        policyPicker = arguments.contains("-demo-policy-picker")
        tunnelSettings = value(after: "-demo-tunnel-settings")
        if screen == "storage" { tab = .router }
        if policyPicker { tab = .clients }
        if (screen != nil || tunnelSettings != nil || policyPicker), tab == nil { tab = .router }
        if detailMAC != nil, tab == nil { tab = .clients }
    }
}

enum AppTab: String, Sendable { case router, clients, networks, settings }
enum ClientGrouping: String, Sendable { case network, policy }
