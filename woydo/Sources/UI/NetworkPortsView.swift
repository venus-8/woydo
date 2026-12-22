import SwiftUI

/// Read-only inventory of bridge membership and port link state from luci-rpc.getNetworkDevices.
struct NetworkPortsView: View {
    let devices: NetworkDevices

    private var bridges: [NetworkDeviceEntry] {
        devices.filter { $0.value.bridge == true }
            .map { NetworkDeviceEntry(name: $0.key, device: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var ports: [NetworkDeviceEntry] {
        devices.filter { $0.value.bridge != true && ($0.value.master != nil || $0.value.devtype == "dsa" || $0.value.devtype == "ethernet") }
            .map { NetworkDeviceEntry(name: $0.key, device: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                NetworkSectionTitle(key: "network.ports")
                if ports.isEmpty {
                    emptyState("network.ports_empty")
                } else {
                    RowCard {
                        VStack(spacing: 0) {
                            ForEach(Array(ports.enumerated()), id: \.element.id) { entry in
                                if entry.offset > 0 { Rectangle().fill(Theme.outline).frame(height: 1) }
                                portRow(name: entry.element.name, device: entry.element.device)
                            }
                        }
                    }
                }

                NetworkSectionTitle(key: "network.bridges")
                if bridges.isEmpty {
                    emptyState("network.bridges_empty")
                } else {
                    ForEach(bridges) { entry in
                        bridgeCard(name: entry.name, bridge: entry.device)
                    }
                }
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.vertical, 16)
        }
        .screenBackground()
    }

    private func bridgeCard(name: String, bridge: NetworkDevice) -> some View {
        RowCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(Typo.titleMd).foregroundStyle(Theme.onSurface)
                        if let mac = bridge.mac {
                            Text(mac).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
                        }
                    }
                    Spacer()
                    NetworkLinkPill(isUp: bridge.up)
                }

                let addresses = (bridge.ipaddrs ?? []) + (bridge.ip6addrs ?? [])
                if !addresses.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(addresses.enumerated()), id: \.offset) { entry in
                            if let address = entry.element.address {
                                CopyableValue(label: nil, value: address, font: Typo.monoSm, copiedFeedback: false)
                            }
                        }
                    }
                }

                let members = bridge.ports ?? []
                if !members.isEmpty {
                    Text("network.bridge_ports \(members.sorted().joined(separator: ", "))")
                        .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant)
                }

                if let stats = bridge.stats {
                    HStack(spacing: 16) {
                        metric("network.rx", value: stats.rx_bytes)
                        metric("network.tx", value: stats.tx_bytes)
                    }
                }
            }
            .padding(16)
        }
    }

    private func portRow(name: String, device: NetworkDevice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(name).font(Typo.titleMd).foregroundStyle(Theme.onSurface)
                Spacer()
                HStack(spacing: 8) {
                    if let speed = device.link?.speed, speed > 0 {
                        Text(linkSpeed(speed, duplex: device.link?.duplex))
                            .font(Typo.labelSm).foregroundStyle(Theme.onSurfaceVariant)
                    }
                    NetworkLinkPill(isUp: device.link?.carrier ?? device.up)
                }
            }
            HStack(spacing: 12) {
                if let parent = device.parent { NetworkLabeledValue(key: "network.parent", value: parent) }
                if let master = device.master { NetworkLabeledValue(key: "network.bridge", value: master) }
                if let mac = device.mac { NetworkLabeledValue(key: "network.mac", value: mac) }
            }
            if let stats = device.stats {
                HStack(spacing: 16) {
                    metric("network.rx", value: stats.rx_bytes)
                    metric("network.tx", value: stats.tx_bytes)
                }
            }
        }
        .padding(14)
    }

    private func metric(_ key: LocalizedStringKey, value: Int64?) -> some View {
        NetworkLabeledValue(key: key, value: value.map(RU.bytes) ?? "—")
    }

    private func linkSpeed(_ mbps: Int, duplex: String?) -> String {
        let isGigabit = mbps >= 1000
        let value = Double(mbps) / (isGigabit ? 1000 : 1)
        let formatter = NumberFormatter()
        let language = Locale.current.language.languageCode?.identifier ?? "ru"
        formatter.locale = ["ru", "en", "es"].contains(language) ? Locale.current : Locale(identifier: "ru_RU")
        formatter.maximumFractionDigits = isGigabit ? 1 : 0
        formatter.minimumFractionDigits = 0
        let number = formatter.string(from: NSNumber(value: value)) ?? String(value)
        let unit: String
        switch language {
        case "en": unit = isGigabit ? "Gbps" : "Mbps"
        case "es": unit = isGigabit ? "Gb/s" : "Mb/s"
        default: unit = isGigabit ? "Гбит/с" : "Мбит/с"
        }
        let base = "\(number) \(unit)"
        guard let duplex, !duplex.isEmpty, duplex != "unknown" else { return base }
        return "\(base) · \(duplex)"
    }

    private func emptyState(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(Typo.bodyMd)
            .foregroundStyle(Theme.onSurfaceVariant)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stitchCard()
    }
}

private struct NetworkDeviceEntry: Identifiable {
    let name: String
    let device: NetworkDevice
    var id: String { name }
}

private struct NetworkLinkPill: View {
    let isUp: Bool?

    var body: some View {
        if let isUp {
            Text(isUp ? LocalizedStringKey("network.link_up") : LocalizedStringKey("network.link_down"))
                .font(Typo.labelMd)
                .foregroundStyle(isUp ? Theme.onSecondaryContainer : Theme.onErrorContainer)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(isUp ? Theme.secondaryContainer : Theme.errorContainer, in: Capsule())
        } else {
            Text("network.link_unknown")
                .font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Theme.surfaceContainer, in: Capsule())
        }
    }
}

private struct NetworkSectionTitle: View {
    let key: LocalizedStringKey
    var body: some View { Text(key).font(Typo.headlineMd).foregroundStyle(Theme.onSurface) }
}

private struct NetworkLabeledValue: View {
    let key: LocalizedStringKey
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(key).font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
            Text(value).font(Typo.monoMd).foregroundStyle(Theme.onSurface).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
