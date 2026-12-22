import SwiftUI

struct RouterView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var language = "ru"
    private var locale: Locale { Locale(identifier: ["ru", "en", "es"].contains(language) ? language : "ru") }

    var body: some View {
        let overview = model.overview
        VStack(spacing: 0) {
            AppHeader(title: overview?.board.model ?? overview?.board.hostname ?? L10n.string("router.fallback", language: language),
                      subtitle: subtitle(overview),
                      online: overview?.wanUp,
                      onRefresh: { Task { await model.refreshOverview() } })
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let failure = model.overviewFailure { FailureLine(failure: failure) }
                    if let overview {
                        statusRow(overview)
                        wanCard(overview)
                        SectionTitle(title: L10n.string("router.resources", locale: locale)).padding(.top, 8)
                        resources(overview)
                        HStack(spacing: 12) {
                            Button { model.selectedScreen = "monitor" } label: { Label("root.monitor", systemImage: "waveform.path.ecg").frame(maxWidth: .infinity).stitchCard() }.buttonStyle(.plain)
                            Button { model.selectedScreen = "storage" } label: { Label("root.storage", systemImage: "externaldrive").frame(maxWidth: .infinity).stitchCard() }.buttonStyle(.plain)
                        }.font(Typo.titleMd).foregroundStyle(Theme.onSurface)
                    } else if model.overviewFailure == nil {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    if let tunnels = model.controlData?.tunnels, !tunnels.isEmpty {
                        SectionTitle(title: L10n.string("tunnels.title", locale: locale), trailing: L10n.format("tunnels.active_count", locale: locale, tunnels.filter(\.isUp).count)).padding(.top, 8)
                        RowCard {
                            ForEach(tunnels) { tunnel in
                                Button { model.selectedTab = .networks; model.selectedNetworkSection = "tunnels" } label: {
                                    HStack(spacing: 8) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(tunnel.id).font(Typo.titleMd).foregroundStyle(Theme.onSurface)
                                            Text(tunnelLine(tunnel)).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant).lineLimit(1)
                                        }
                                        Spacer(minLength: 8)
                                        TunnelStatePill(tunnel: tunnel)
                                    }
                                    .padding(.horizontal, 16).padding(.vertical, 12)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if let overview {
                        ExpandCard(icon: "wifi.router", title: L10n.string("router.system", locale: locale), subtitle: systemSubtitle(overview)) {
                            VStack(alignment: .leading, spacing: 12) {
                                if let value = overview.board.model { LabeledValue(label: L10n.string("router.model", locale: locale), value: value) }
                                if let value = overview.board.hostname { LabeledValue(label: L10n.string("router.hostname", locale: locale), value: value, mono: true) }
                                if let value = overview.board.release?.description ?? overview.board.release?.version { LabeledValue(label: L10n.string("router.release", locale: locale), value: value) }
                                if let value = overview.board.kernel { LabeledValue(label: L10n.string("router.kernel", locale: locale), value: value, mono: true) }
                                if let sha = model.certificateSHA256 { LabeledValue(label: L10n.string("router.certificate", locale: locale), value: sha, mono: true) }
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.pageMargin)
                .padding(.vertical, 12)
            }
            .refreshable { await model.refreshOverview() }
        }
        .screenBackground()
    }

    private func subtitle(_ overview: RouterOverview?) -> String? {
        let release = overview?.board.release
        let os = [release?.distribution ?? "OpenWrt", release?.version].compactMap { $0 }.joined(separator: " ")
        return model.connectedTo.isEmpty ? os : "\(model.connectedTo) · \(os)"
    }

    private func systemSubtitle(_ overview: RouterOverview) -> String {
        [overview.board.release?.version, overview.board.kernel.map { L10n.string("router.kernel", locale: locale) + " \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }

    private func tunnelLine(_ tunnel: Tunnel) -> String {
        var parts: [String] = []
        if let age = tunnel.lastHandshakeAge { parts.append(L10n.string("tunnel.handshake", locale: locale) + " \(age) \(language == "ru" ? "с" : "s")") }
        else if let uptime = tunnel.uptime { parts.append(L10n.string("router.up", locale: locale) + " " + RU.duration(uptime)) }
        if let endpoint = tunnel.endpoint { parts.append(endpoint) }
        return parts.isEmpty ? (tunnel.kind ?? "—") : parts.joined(separator: " · ")
    }

    private func statusRow(_ overview: RouterOverview) -> some View {
        HStack {
            if let up = overview.wanUp {
                HStack(spacing: 6) {
                    Circle().fill(up ? Theme.success : Theme.error).frame(width: 8, height: 8)
                    Text(up ? "router.online" : "router.offline").font(Typo.labelMd)
                }
                .foregroundStyle(up ? Theme.onSecondaryContainer : Theme.onErrorContainer)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(up ? Theme.secondaryContainer : Theme.errorContainer, in: Capsule())
            }
            Spacer()
            if let uptime = overview.info.uptime {
                Text(L10n.format("router.uptime", locale: locale, RU.duration(uptime))).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
            }
        }
    }

    private func wanCard(_ overview: RouterOverview) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("router.wan_connection").font(Typo.titleMd).foregroundStyle(Theme.onSurface)
                Spacer()
                Text(overview.wanUp.map { $0 ? L10n.string("router.wan_connected", locale: locale) : L10n.string("router.wan_disconnected", locale: locale) } ?? L10n.string("router.unknown_status", locale: locale))
                    .font(Typo.labelMd)
                    .foregroundStyle(overview.wanUp == true ? Theme.onSecondaryContainer : Theme.onSurfaceVariant)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(overview.wanUp == true ? Theme.secondaryContainer : Theme.surfaceContainer, in: Capsule())
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    copyableAddress(label: "router.ipv4", address: overview.wanIPv4.first)
                    LabeledValue(label: language == "en" ? "Interface" : language == "es" ? "Interfaz" : "Интерфейс", value: overview.wanDevice ?? "—", mono: true)
                }
                if !overview.wanIPv6.isEmpty {
                    Rectangle().fill(Theme.outline).frame(height: 1)
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(overview.wanIPv6, id: \.self) { address in
                            copyableAddress(label: "router.ipv6", address: address)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stitchCard()
    }

    private func copyableAddress(label: String, address: String?) -> some View {
        Group {
            if let address, !address.isEmpty {
                CopyableValue(label: label, value: address,
                              copyAccessibilityLabel: "router.copy_ip", copiedAccessibilityLabel: "router.ip_copied",
                              font: Typo.monoSm)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(label).font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                    Text("—").font(Typo.monoSm).foregroundStyle(Theme.onSurface).frame(minHeight: 44, alignment: .leading)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func resources(_ overview: RouterOverview) -> some View {
        let load = overview.info.load?.prefix(3).map { Double($0) / 65536 }
        let memory = overview.info.memory
        let total = memory.flatMap { $0.total }.map(Int64.init)
        let used = total.map { $0 - Int64(memory?.available ?? memory?.free ?? 0) }
        return HStack(alignment: .top, spacing: 12) {
            if let load, let first = load.first {
                MetricCard(title: L10n.string("router.load", locale: locale), icon: "cpu", value: String(format: "%.2f", first),
                           caption: load.map { String(format: "%.2f", $0) }.joined(separator: " · "))
            }
            if let used, let total {
                MetricCard(title: L10n.string("router.ram", locale: locale), icon: "memorychip", value: megabytes(used).0, unit: megabytes(used).1,
                           caption: L10n.string("router.of", locale: locale) + " \(megabytes(total).0) \(megabytes(total).1)")
            }
        }
    }

    private func megabytes(_ bytes: Int64) -> (String, String) {
        let mb = Double(bytes) / 1_048_576
        return mb >= 1024 ? (String(format: "%.1f", mb / 1024), L10n.string("unit.gb", locale: locale)) : (String(format: "%.0f", mb), L10n.string("unit.mb", locale: locale))
    }
}

struct MetricCard: View {
    var title: String
    var icon: String
    var value: String
    var unit: String?
    var caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                Spacer()
                Image(systemName: icon).font(.system(size: 14)).foregroundStyle(Theme.primary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(Typo.latinHeadline(26)).foregroundStyle(Theme.onSurface)
                if let unit { Text(unit).font(Typo.headline(15, .semibold)).foregroundStyle(Theme.onSurface) }
            }
            Text(caption).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stitchCard(padding: 14)
    }
}

/// Collapsible card like Stitch's `<details>`: icon tile, title, subtitle, chevron.
struct ExpandCard<Content: View>: View {
    var icon: String
    var title: String
    var subtitle: String
    @State private var open = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } } label: {
                HStack(spacing: 12) {
                    Image(systemName: icon).font(.system(size: 18)).foregroundStyle(Theme.primary).frame(width: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(Typo.titleMd).foregroundStyle(Theme.onSurface)
                        Text(subtitle).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.onSurfaceVariant).rotationEffect(.degrees(open ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                Rectangle().fill(Theme.outline).frame(height: 1)
                content
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stitchCard()
    }
}
