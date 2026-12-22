import Foundation

struct RouterClient: Identifiable, Equatable, Sendable {
    /// Lowercase MAC.
    let mac: String
    var id: String { mac }
    let name: String
    let hasName: Bool
    let ipv4: [String]
    let ipv6: [String]
    /// Logical network (`home`, `v6only`); nil when the router does not say.
    let network: String?
    /// Nil for a wired (or silent) client.
    let ssid: String?
    let wirelessInterface: String?
    let signal: Int?
    /// kbit/s
    let txRate: Int?
    let rxRate: Int?
    let connectedSeconds: Int?
    let leaseIPv4: String?
    let leaseExpires: Int?
    /// Exit policy bound to this MAC in the policy file; nil when none or no file.
    let policy: String?

    var isWireless: Bool { ssid != nil }
    var connectionLabel: String { ssid ?? "wired" }
}

struct ClientsResult: Equatable, Sendable {
    let clients: [RouterClient]
    let wirelessAccessPoints: [WirelessAccessPoint]
    /// False when the router has no readable policy file: the badge and the second grouping stay hidden.
    let policyAvailable: Bool

    init(clients: [RouterClient], wirelessAccessPoints: [WirelessAccessPoint] = [], policyAvailable: Bool) {
        self.clients = clients
        self.wirelessAccessPoints = wirelessAccessPoints
        self.policyAvailable = policyAvailable
    }
}

/// One configured wireless interface. Keep interfaces separate even when they share an SSID.
struct WirelessAccessPoint: Identifiable, Equatable, Sendable {
    let id: String
    let ssid: String
    let enabled: Bool
    let mode: String?
    let channel: String?
    let encryption: String?
}

struct RouterOverview: Equatable, Sendable {
    let board: BoardInfo
    let info: SystemInfo
    let wanUp: Bool?
    let wanIPv4: [String]
    let wanIPv6: [String]
    var wanDevice: String? = nil
}
