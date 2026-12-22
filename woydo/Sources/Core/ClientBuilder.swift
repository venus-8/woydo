import Foundation

struct ClientInputs: Sendable {
    var hints: HostHints
    var leases: DHCPLeases
    var wireless: WirelessDevices
    var netDevices: NetworkDevices
    var dump: InterfaceDump
    /// Station lists keyed by Wi-Fi interface name.
    var assoc: [String: AssocList]
    /// Text of the policy file; nil when the router does not expose it.
    var policyText: String?
}

/// Combines router inventory, leases, and station data into a client list without I/O.
enum ClientBuilder {
    static func build(_ input: ClientInputs) -> ClientsResult {
        let routerMACs = Set(input.netDevices.values.compactMap { $0.mac?.lowercased() })
        let wanSubnets = input.dump.interface
            .filter { $0.interface == "wan" }
            .flatMap { $0.ipv4 ?? [] }

        var wifi: [String: (ssid: String?, network: String?)] = [:]
        for radio in input.wireless.values {
            for iface in radio.interfaces ?? [] {
                guard let ifname = iface.ifname else { continue }
                wifi[ifname] = (iface.config?.ssid, iface.config?.network?.first)
            }
        }
        var stations: [String: (ifname: String, station: AssocList.Station)] = [:]
        for (ifname, list) in input.assoc {
            for station in list.results ?? [] {
                stations[station.mac.lowercased()] = (ifname, station)
            }
        }
        var leases: [String: DHCPLeases.Lease] = [:]
        for lease in input.leases.dhcp_leases ?? [] {
            if let mac = lease.macaddr?.lowercased() { leases[mac] = lease }
        }
        let policies = input.policyText.map(parsePolicies) ?? [:]

        var clients: [RouterClient] = []
        for (rawMAC, hint) in input.hints {
            let mac = rawMAC.lowercased()
            guard !routerMACs.contains(mac) else { continue }
            let v4 = hint.ipaddrs ?? []
            let v6 = (hint.ip6addrs ?? []).sorted { lhs, rhs in
                IPAddress.isLinkLocal(lhs) == IPAddress.isLinkLocal(rhs) ? lhs < rhs : !IPAddress.isLinkLocal(lhs)
            }
            if !v4.isEmpty, v4.allSatisfy({ address in
                wanSubnets.contains { IPAddress.contains(prefix: $0.address, mask: $0.mask, address: address) }
            }) { continue }

            let lease = leases[mac]
            let name = [hint.name, lease?.hostname]
                .compactMap { $0 }
                .map(stripLAN)
                .first { !$0.isEmpty }
            var ssid: String?
            var network: String?
            var station: AssocList.Station?
            if let found = stations[mac] {
                station = found.station
                ssid = wifi[found.ifname]?.ssid
                network = wifi[found.ifname]?.network
            } else {
                network = networkForWired(v4: v4, v6: v6, dump: input.dump)
            }
            clients.append(RouterClient(
                mac: mac,
                name: name ?? mac,
                hasName: name != nil,
                ipv4: v4,
                ipv6: v6,
                network: network,
                ssid: ssid,
                wirelessInterface: stations[mac]?.ifname,
                signal: station?.signal,
                txRate: station?.tx?.rate,
                rxRate: station?.rx?.rate,
                connectedSeconds: station?.connected_time,
                leaseIPv4: lease?.ipaddr,
                leaseExpires: lease?.expires,
                policy: policies[mac]
            ))
        }
        clients.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let accessPoints = input.wireless.keys.sorted().flatMap { radioName in
            (input.wireless[radioName]?.interfaces ?? []).enumerated().compactMap { index, iface -> WirelessAccessPoint? in
                guard let ssid = iface.config?.ssid, !ssid.isEmpty else { return nil }
                let id = iface.ifname ?? "\(radioName)-\(index)"
                return WirelessAccessPoint(
                    id: id,
                    ssid: ssid,
                    enabled: iface.config?.disabled != true,
                    mode: iface.config?.mode,
                    channel: iface.iwinfo?.channel.map(String.init) ?? iface.config?.channel,
                    encryption: iface.config?.encryption
                )
            }
        }
        return ClientsResult(clients: clients, wirelessAccessPoints: accessPoints, policyAvailable: input.policyText != nil)
    }

    static func parsePolicies(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count >= 2, !fields[0].hasPrefix("#") else { continue }
            result[fields[0].lowercased()] = String(fields[1])
        }
        return result
    }

    private static func stripLAN(_ name: String) -> String {
        name.hasSuffix(".lan") ? String(name.dropLast(4)) : name
    }

    /// Network whose subnet holds one of the client's addresses; nil when none does.
    private static func networkForWired(v4: [String], v6: [String], dump: InterfaceDump) -> String? {
        let candidates = dump.interface.filter { !["loopback", "wan", "wan6"].contains($0.interface) }
        for address in v4 {
            for iface in candidates where (iface.ipv4 ?? []).contains(where: {
                IPAddress.contains(prefix: $0.address, mask: $0.mask, address: address)
            }) { return iface.interface }
        }
        for address in v6 where !IPAddress.isLinkLocal(address) {
            for iface in candidates where (iface.prefixAssignments ?? []).contains(where: {
                IPAddress.contains(prefix: $0.address, mask: $0.mask, address: address)
            }) { return iface.interface }
        }
        return nil
    }
}
