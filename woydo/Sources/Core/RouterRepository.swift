import Foundation

/// The read calls behind the two tabs. Calls run one after another (the router serves at most 3 at once).
struct RouterRepository: Sendable {
    let client: UbusClient

    func backup() async throws -> Data {
        let reply: BackupArchiveReply = try await client.call("woydo", "backup", recoverExpiredSession: false)
        return try Self.decodeBackup(reply)
    }

    static func decodeBackup(_ reply: BackupArchiveReply) throws -> Data {
        guard reply.ok else {
            if reply.error == "too_large" {
                throw BackupExportError.tooLarge
            }
            throw UbusError.pluginRefusal(reply.error)
        }
        guard let size = reply.size, let encoded = reply.archiveBase64,
              (1...1_048_576).contains(size),
              let data = Data(base64Encoded: encoded.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")),
              data.count == size else {
            throw UbusError.decoding("backup: invalid or oversized configuration archive")
        }
        return data
    }

    func monitor() async throws -> (SystemInfo, MonitorStats?, [String: DeviceCounters.Entry]) {
        let info: SystemInfo = try await client.call("system", "info")
        var stats: MonitorStats? = try? await client.call("woydo", "stats", recoverExpiredSession: false)
        if stats == nil {
            let count: FileRead? = try? await client.call("file", "read", args: ["path": .string("/proc/sys/net/netfilter/nf_conntrack_count")], recoverExpiredSession: false)
            let max: FileRead? = try? await client.call("file", "read", args: ["path": .string("/proc/sys/net/netfilter/nf_conntrack_max")], recoverExpiredSession: false)
            stats = MonitorStats(ok: true, cpu: nil, cores: nil,
                                 conntrack: MonitorStats.Conntrack(count: count.flatMap { Int($0.data.trimmingCharacters(in: .whitespacesAndNewlines)) }, max: max.flatMap { Int($0.data.trimmingCharacters(in: .whitespacesAndNewlines)) }), temps: nil)
        }
        let devices: [String: DeviceCounters.Entry] = (try? await client.call("network.device", "status")) ?? [:]
        return (info, stats, devices)
    }

    func trafficCounters() async throws -> [String: DeviceCounters.Entry] {
        try await client.call("network.device", "status")
    }

    func storage() async throws -> (MountPointsReply?, StorageReply?) {
        let points: MountPointsReply?
        let pointsFailure: (any Error)?
        do {
            points = try await client.call("luci", "getMountPoints", recoverExpiredSession: false)
            pointsFailure = nil
        } catch {
            if ErrorDiagnostic.isCancellation(error) { throw error }
            points = nil
            pointsFailure = error
        }

        do {
            let enriched: StorageReply = try await client.call("woydo", "storage", recoverExpiredSession: false)
            return (points, enriched)
        } catch {
            if ErrorDiagnostic.isCancellation(error) { throw error }
            if points != nil { return (points, nil) }
            if let error = error as? UbusError, error.code == .apiUnavailable {
                guard let pointsFailure = pointsFailure as? UbusError else { throw error }
                switch pointsFailure {
                case .accessDenied, .server(.jsonRPC(-32000)), .server(.ubus(3)), .server(.ubus(4)):
                    return (nil, nil)
                default:
                    throw pointsFailure
                }
            }
            throw error
        }
    }

    func tunnelConfig(_ id: String) async throws -> TunnelConfigReply {
        try await client.call("woydo", "tunnel_config", args: ["id": .string(id)], recoverExpiredSession: false)
    }

    func circle6() async throws -> Circle6Reply {
        try await client.call("woydo", "circle6", recoverExpiredSession: false)
    }

    func connTop() async throws -> ConnTopReply {
        try await client.call("woydo", "conn_top", args: ["limit": .int(10)], recoverExpiredSession: false)
    }

    func overview() async throws -> RouterOverview {
        let board: BoardInfo = try await client.call("system", "board")
        let info: SystemInfo = try await client.call("system", "info")
        let dump: InterfaceDump = try await client.call("network.interface", "dump")
        let wan = dump.interface.first { $0.interface == "wan" }
        let wan6 = dump.interface.first { $0.interface == "wan6" }
        return RouterOverview(
            board: board,
            info: info,
            wanUp: wan?.up,
            wanIPv4: (wan?.ipv4 ?? []).map(\.address),
            wanIPv6: ((wan6?.ipv6 ?? []) + (wan?.ipv6 ?? [])).map(\.address),
            wanDevice: wan?.l3Device
        )
    }

    func clients() async throws -> ClientsResult {
        let hints: HostHints = try await client.call("luci-rpc", "getHostHints")
        let leases: DHCPLeases = try await client.call("luci-rpc", "getDHCPLeases")
        let wireless: WirelessDevices = try await client.call("luci-rpc", "getWirelessDevices")
        let configuredWireless: WirelessConfigReply? = try? await client.call(
            "woydo", "wifi_inventory", recoverExpiredSession: false
        )
        let netDevices: NetworkDevices = try await client.call("luci-rpc", "getNetworkDevices")
        let dump: InterfaceDump = try await client.call("network.interface", "dump")

        var assoc: [String: AssocList] = [:]
        for radio in wireless.values {
            for iface in radio.interfaces ?? [] where iface.config?.disabled != true {
                guard let ifname = iface.ifname else { continue }
                assoc[ifname] = try await client.call("iwinfo", "assoclist", args: ["device": .string(ifname)])
            }
        }
        let result = ClientBuilder.build(ClientInputs(
            hints: hints, leases: leases, wireless: wireless, netDevices: netDevices,
            dump: dump, assoc: assoc, policyText: await policyText()
        ))
        return ClientsResult(clients: result.clients,
                             wirelessAccessPoints: Self.mergeWirelessInventory(
                                active: result.wirelessAccessPoints, configured: configuredWireless,
                                activeSections: Set(wireless.values.flatMap { $0.interfaces ?? [] }.compactMap(\.section))
                             ),
                             policyAvailable: result.policyAvailable)
    }

    static func mergeWirelessInventory(active: [WirelessAccessPoint], configured: WirelessConfigReply?, activeSections: Set<String> = []) -> [WirelessAccessPoint] {
        guard configured?.ok == true else { return active }
        let configuredDisabled = (configured?.interfaces ?? []).compactMap { config -> WirelessAccessPoint? in
            guard !activeSections.contains(config.id), let ssid = config.ssid, !ssid.isEmpty else { return nil }
            return WirelessAccessPoint(id: config.id, ssid: ssid, enabled: false, mode: config.mode,
                                       channel: config.channel, encryption: config.encryption)
        }
        return active + configuredDisabled
    }

    func networkDevices() async throws -> NetworkDevices {
        try await client.call("luci-rpc", "getNetworkDevices")
    }

    func controlData() async throws -> ControlData {
        do {
            let policies: PoliciesReply = try await client.call("woydo", "policies", recoverExpiredSession: false)
            let bindings: BindingsReply = try await client.call("woydo", "bindings", recoverExpiredSession: false)
            let tunnels: TunnelsReply = try await client.call("woydo", "tunnels", recoverExpiredSession: false)
            guard policies.ok, bindings.ok, tunnels.ok,
                  let policyList = policies.policies, let bindingList = bindings.bindings, let tunnelList = tunnels.tunnels else {
                throw UbusError.pluginRefusal([policies.error, bindings.error, tunnels.error].compactMap { $0 }.first)
            }
            return ControlData(apiInstalled: true, policies: policyList, bindings: bindingList, tunnels: tunnelList, apiFailure: nil)
        } catch let error as UbusError where error.code == .apiUnavailable {
            let dump: InterfaceDump = try await client.call("network.interface", "dump")
            let fallback = ["nbg1": "awg0", "nl": "awg_nl", "ultra": "awg_ultra", "iproxy": "iproxy"]
                .compactMap { id, iface -> Tunnel? in
                    guard let entry = dump.interface.first(where: { $0.interface == iface }) else { return nil }
                    return Tunnel(id: id, kind: nil, device: entry.l3Device, iface: iface, service: nil,
                                  running: nil, netifdUp: entry.up, uptime: entry.uptime, lastHandshakeAge: nil,
                                  rxBytes: nil, txBytes: nil, endpoint: nil, policies: nil)
                }
            return ControlData(apiInstalled: false, policies: [], bindings: [], tunnels: fallback, apiFailure: error)
        }
    }

    func bind(mac: String, policy: String, name: String? = nil) async throws -> BindReply {
        var args: [String: JSONValue] = ["mac": .string(mac.lowercased()), "policy": .string(policy)]
        // Same rule as the plugin; an invalid name is omitted rather than sent.
        if let name, name.range(of: "^[A-Za-z0-9][A-Za-z0-9._-]{0,31}$", options: .regularExpression) != nil { args["name"] = .string(name) }
        let reply: BindReply = try await client.call("woydo", "bind", args: args, recoverExpiredSession: false)
        guard reply.ok else { throw UbusError.pluginRefusal(reply.error) }
        return reply
    }

    func setTunnel(_ id: String, state: String) async throws -> TunnelSetReply {
        let reply: TunnelSetReply = try await client.call("woydo", "tunnel_set", args: ["id": .string(id), "state": .string(state)], recoverExpiredSession: false)
        guard reply.ok else { throw UbusError.pluginRefusal(reply.error) }
        return reply
    }

    /// The exit-policy file is an extension of this router. Any refusal means "no policy file": no error.
    private func policyText() async -> String? {
        do {
            let file: FileRead = try await client.call(
                "file", "read",
                args: ["path": .string(UbusClient.readablePolicyPath)],
                recoverExpiredSession: false
            )
            return file.data
        } catch {
            return nil
        }
    }
}

enum BackupExportError: Error {
    case tooLarge
}
