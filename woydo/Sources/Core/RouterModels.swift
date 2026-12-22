import Foundation

// Decoding models for the ubus payloads the app reads. Every field the app does not need is omitted,
// and most fields are optional: ubus omits empty values and differs between builds.
// `luci-rpc.getWirelessDevices` carries the Wi-Fi key in `interfaces[].config.key`: no model here has a
// `key` property, so that field is never decoded, stored or shown.

struct BoardInfo: Decodable, Equatable, Sendable {
    struct Release: Decodable, Equatable, Sendable {
        let distribution: String?
        let version: String?
        let revision: String?
        let description: String?
    }
    let hostname: String?
    let model: String?
    let kernel: String?
    let release: Release?
}

struct SystemInfo: Decodable, Equatable, Sendable {
    struct Memory: Decodable, Equatable, Sendable {
        let total: Int?
        let free: Int?
        let available: Int?
    }
    let uptime: Int?
    let load: [Int]?
    let memory: Memory?
    let root: DiskSpace?
    let tmp: DiskSpace?
}

struct DiskSpace: Decodable, Equatable, Sendable { let total: Int?; let free: Int? }

struct BackupArchiveReply: Decodable, Equatable, Sendable {
    let ok: Bool
    let size: Int?
    let archiveBase64: String?
    let error: String?
    let message: String?

    private enum CodingKeys: String, CodingKey {
        case ok, size, error, message
        case archiveBase64 = "archive_base64"
    }
}

struct CPUStats: Decodable, Equatable, Sendable {
    let user: Int64; let nice: Int64; let system: Int64; let idle: Int64
    let iowait: Int64; let irq: Int64; let softirq: Int64; let steal: Int64
    var total: Int64 { user + nice + system + idle + iowait + irq + softirq + steal }
    var idleTotal: Int64 { idle + iowait }
}
struct MonitorStats: Decodable, Equatable, Sendable {
    struct Conntrack: Decodable, Equatable, Sendable { let count: Int?; let max: Int? }
    struct Temperature: Decodable, Equatable, Sendable { let zone: String; let celsius: Double }
    let ok: Bool; let cpu: CPUStats?; let cores: Int?; let conntrack: Conntrack?; let temps: [Temperature]?
}
struct DeviceCounters: Decodable, Equatable, Sendable { let rxBytes: Int64?; let txBytes: Int64?
    private enum CodingKeys: String, CodingKey { case rxBytes = "rx_bytes"; case txBytes = "tx_bytes" }
    struct Entry: Decodable, Equatable, Sendable { let statistics: DeviceCounters? }
}
struct StorageReply: Decodable, Equatable, Sendable {
    struct Mount: Decodable, Identifiable, Equatable, Sendable {
        var id: String { mount }; let device: String?; let mount: String; let fstype: String?; let ro: Bool?
        let usb: Bool?; let vendor: String?; let model: String?; let total: Int64?; let used: Int64?; let avail: Int64?
    }
    let ok: Bool; let mounts: [Mount]?
}
struct MountPointsReply: Decodable, Equatable, Sendable {
    struct Mount: Decodable, Identifiable, Equatable, Sendable { var id: String { mount }; let device: String?; let mount: String; let size: Int64?; let avail: Int64?; let free: Int64? }
    let result: [Mount]?
}
struct TunnelConfigReply: Decodable, Equatable, Sendable {
    struct Config: Decodable, Identifiable, Equatable, Sendable {
        struct Peer: Decodable, Identifiable, Equatable, Sendable {
            var id: String { peerID }; let peerID: String; let endpoint: String?; let allowedIPs: [String]?; let keepalive: Int?; let lastHandshakeAge: Int?; let rxBytes: Int64?; let txBytes: Int64?
            private enum CodingKeys: String, CodingKey { case peerID = "peer_id"; case endpoint, keepalive; case allowedIPs = "allowed_ips"; case lastHandshakeAge = "last_handshake_age"; case rxBytes = "rx_bytes"; case txBytes = "tx_bytes" }
        }
        let id: String; let kind: String?; let device: String?; let iface: String?; let mtu: Int?; let addresses: [String]?; let listenPort: Int?; let obfuscation: Bool?; let peers: [Peer]?
        private enum CodingKeys: String, CodingKey { case id, kind, device, iface, mtu, addresses, peers; case listenPort = "listen_port"; case obfuscation }
    }
    let ok: Bool; let tunnels: [Config]?
}
struct ConnTopReply: Decodable, Equatable, Sendable {
    struct Source: Decodable, Equatable, Sendable { let src: String; let count: Int }
    let ok: Bool; let truncated: Bool?; let total: Int?; let unreplied: Int?; let byProto: [String: Int]?; let tcpStates: [String: Int]?; let topSrc: [Source]?
    private enum CodingKeys: String, CodingKey { case ok, truncated, total, unreplied; case byProto = "by_proto"; case tcpStates = "tcp_states"; case topSrc = "top_src" }
}
struct Circle6Reply: Decodable, Equatable, Sendable {
    struct Process: Decodable, Equatable, Sendable { let service: String?; let enabled: Bool?; let running: Bool?; let uptimeS: Int?; let rssKB: Int?; private enum CodingKeys: String, CodingKey { case service, enabled, running; case uptimeS = "uptime_s"; case rssKB = "rss_kb" } }
    struct Nat64: Decodable, Equatable, Sendable { struct Instance: Decodable, Identifiable, Equatable, Sendable { var id: String { instance }; let instance: String; let policy: String?; let running: Bool?; let uptimeS: Int?; let rssKB: Int?; let tun: String?; let tunUp: Bool?; let rxBytes: Int64?; let txBytes: Int64?; private enum CodingKeys: String, CodingKey { case instance, policy, running, tun; case uptimeS = "uptime_s"; case rssKB = "rss_kb"; case tunUp = "tun_up"; case rxBytes = "rx_bytes"; case txBytes = "tx_bytes" } }
        let enabled: Bool?; let expected: Int?; let running: Int?; let instances: [Instance]?
    }
    let ok: Bool; let dns64: Process?; let nat64: Nat64?
}

struct AddressMask: Decodable, Equatable, Sendable {
    let address: String
    let mask: Int
}

struct PrefixAssignment: Decodable, Equatable, Sendable {
    struct Local: Decodable, Equatable, Sendable {
        let address: String
        let mask: Int
    }
    let address: String
    let mask: Int
    let localAddress: Local?

    private enum CodingKeys: String, CodingKey {
        case address, mask
        case localAddress = "local-address"
    }
}

struct NetworkInterface: Decodable, Equatable, Sendable {
    let interface: String
    let up: Bool?
    let proto: String?
    let uptime: Int?
    let l3Device: String?
    let ipv4: [AddressMask]?
    let ipv6: [AddressMask]?
    let prefixAssignments: [PrefixAssignment]?

    private enum CodingKeys: String, CodingKey {
        case interface, up, proto, uptime
        case l3Device = "l3_device"
        case ipv4 = "ipv4-address"
        case ipv6 = "ipv6-address"
        case prefixAssignments = "ipv6-prefix-assignment"
    }
}

struct InterfaceDump: Decodable, Equatable, Sendable {
    let interface: [NetworkInterface]
}

struct HostHint: Decodable, Equatable, Sendable {
    let name: String?
    let ipaddrs: [String]?
    let ip6addrs: [String]?
}
typealias HostHints = [String: HostHint]

struct DHCPLeases: Decodable, Equatable, Sendable {
    struct Lease: Decodable, Equatable, Sendable {
        let expires: Int?
        let hostname: String?
        let macaddr: String?
        let ipaddr: String?
    }
    let dhcp_leases: [Lease]?
}

struct WirelessRadio: Decodable, Equatable, Sendable {
    struct Interface: Decodable, Equatable, Sendable {
        struct Config: Decodable, Equatable, Sendable {
            let ssid: String?
            let network: [String]?
            let disabled: Bool?
            let mode: String?
            let channel: String?
            let encryption: String?
        }
        struct IWInfo: Decodable, Equatable, Sendable {
            let channel: Int?
        }
        let section: String?
        let ifname: String?
        let config: Config?
        let iwinfo: IWInfo?
    }
    let interfaces: [Interface]?
}
typealias WirelessDevices = [String: WirelessRadio]

/// Sanitized configuration inventory from the router's Woydo plugin.
struct WirelessConfigReply: Decodable, Equatable, Sendable {
    struct Section: Decodable, Equatable, Sendable {
        let id: String
        let ssid: String?
        let enabled: Bool
        let mode: String?
        let channel: String?
        let encryption: String?
        let radio: String?
    }
    let ok: Bool
    let interfaces: [Section]?
}

struct NetworkDevice: Decodable, Equatable, Sendable {
    struct Address: Decodable, Equatable, Sendable {
        let address: String?
        let netmask: String?
        let broadcast: String?
    }

    struct Stats: Decodable, Equatable, Sendable {
        let rx_bytes: Int64?
        let tx_bytes: Int64?
        let rx_errors: Int64?
        let tx_errors: Int64?
    }

    struct Link: Decodable, Equatable, Sendable {
        let speed: Int?
        let duplex: String?
        let carrier: Bool?
    }

    let name: String?
    let bridge: Bool?
    let ports: [String]?
    let up: Bool?
    let devtype: String?
    let mac: String?
    let master: String?
    let parent: String?
    let ipaddrs: [Address]?
    let ip6addrs: [Address]?
    let stats: Stats?
    let link: Link?
}
typealias NetworkDevices = [String: NetworkDevice]

struct AssocList: Decodable, Equatable, Sendable {
    struct Station: Decodable, Equatable, Sendable {
        struct Rate: Decodable, Equatable, Sendable {
            let rate: Int?
        }
        let mac: String
        let signal: Int?
        let connected_time: Int?
        let rx: Rate?
        let tx: Rate?
    }
    let results: [Station]?
}

struct FileRead: Decodable, Equatable, Sendable {
    let data: String
}

struct WoydoReply: Decodable, Equatable, Sendable { let ok: Bool; let error: String?; let message: String? }

struct Policy: Decodable, Identifiable, Equatable, Sendable {
    let id: String; let name: String; let mark: String?; let table: Int?; let tunnel: String?; let ipv4: Bool?; let note: String?
}
struct PoliciesReply: Decodable, Equatable, Sendable { let ok: Bool; let policies: [Policy]?; let error: String?; let message: String? }

struct PolicyBinding: Codable, Identifiable, Equatable, Sendable {
    let mac: String; let policy: String; let name: String?
    var id: String { mac }
    /// The plugin writes "-" when the file line has no name.
    var displayName: String { (name == nil || name == "-" || name == "") ? mac : name! }
}
struct BindingsReply: Decodable, Equatable, Sendable { let ok: Bool; let bindings: [PolicyBinding]?; let error: String?; let message: String? }
struct BindReply: Decodable, Equatable, Sendable { let ok: Bool; let dryRun: Bool?; let mac: String?; let policy: String?; let previous: String?; let kicked: [String]?; let output: String?; let error: String?; let message: String?
    private enum CodingKeys: String, CodingKey { case ok, mac, policy, previous, kicked, output, error, message; case dryRun = "dry_run" }
}

struct Tunnel: Decodable, Identifiable, Equatable, Sendable {
    let id: String; let kind: String?; let device: String?; let iface: String?; let service: String?
    let running: Bool?; let netifdUp: Bool?; let uptime: Int?; let lastHandshakeAge: Int?
    let rxBytes: Int64?; let txBytes: Int64?; let endpoint: String?; let policies: [String]?
    private enum CodingKeys: String, CodingKey {
        case id, kind, device, iface, service, running, uptime, endpoint, policies
        case netifdUp = "netifd_up"; case lastHandshakeAge = "last_handshake_age"
        case rxBytes = "rx_bytes"; case txBytes = "tx_bytes"
    }
    var isUp: Bool { running ?? netifdUp ?? false }
}
struct TunnelsReply: Decodable, Equatable, Sendable { let ok: Bool; let now: Int?; let tunnels: [Tunnel]?; let error: String?; let message: String? }
struct TunnelSetReply: Decodable, Equatable, Sendable { let ok: Bool; let id: String?; let state: String?; let running: Bool?; let error: String?; let message: String? }

struct ControlData: Equatable, Sendable {
    let apiInstalled: Bool
    let policies: [Policy]
    let bindings: [PolicyBinding]
    let tunnels: [Tunnel]
    let apiFailure: UbusError?
}
struct RouterControlState: Equatable, Sendable {
    let data: ControlData?
    let failure: String?
}
