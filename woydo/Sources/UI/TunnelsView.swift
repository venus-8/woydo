import SwiftUI

struct TunnelsView: View {
    var showsHeader = true
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var language = "ru"
    private var locale: Locale { Locale(identifier: ["ru", "en", "es"].contains(language) ? language : "ru") }
    @State private var busyID: String?

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader { AppHeader(title: model.overview?.board.model ?? L10n.string("router.fallback", language: language),
                      subtitle: model.connectedTo.isEmpty ? nil : model.connectedTo,
                      online: model.overview?.wanUp,
                      onRefresh: { Task { await model.refreshControl() } }) }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SectionTitle(title: L10n.string("tunnels.title", language: language), trailing: model.controlData.map { L10n.format("tunnels.active_count", locale: locale, $0.tunnels.filter(\.isUp).count) })
                    if model.controlAPIUnavailable {
                        Text(model.controlUnavailableMessage("tunnels.api_unavailable"))
                            .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant).stitchCard()
                    }
                    if let failure = model.controlFailure { FailureLine(failure: failure) }
                    if let tunnels = model.controlData?.tunnels {
                        ForEach(tunnels) { tunnel in card(tunnel) }
                    } else if model.controlLoading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(.horizontal, Theme.pageMargin)
                .padding(.vertical, 16)
            }
            .refreshable { await model.refreshControl() }
        }
        .screenBackground()
        .task { if model.controlData == nil { await model.refreshControl() } }
    }

    private func card(_ tunnel: Tunnel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tunnel.id).font(Typo.titleLg).foregroundStyle(Theme.onSurface)
                    Text([tunnel.kind, tunnel.endpoint].compactMap { $0 }.joined(separator: " · "))
                        .font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant).lineLimit(1)
                }
                Spacer()
                TunnelStatePill(tunnel: tunnel)
            }
            Button { model.selectedScreen = "tunnel:\(tunnel.id)" } label: { Label("tunnels.settings", systemImage: "info.circle").font(Typo.labelMd).foregroundStyle(Theme.primary) }
                .buttonStyle(.plain)
            HStack(spacing: 16) {
                if let age = tunnel.lastHandshakeAge {
                    stat(L10n.string("tunnel.handshake", locale: locale), "\(age) \(L10n.string("unit.seconds_short", locale: locale))")
                }
                else if let uptime = tunnel.uptime { stat(L10n.string("tunnels.uptime", language: language), RU.duration(uptime)) }
                if tunnel.rxBytes != nil { stat("RX", RU.bytes(tunnel.rxBytes)) }
                if tunnel.txBytes != nil { stat("TX", RU.bytes(tunnel.txBytes)) }
            }
            Rectangle().fill(Theme.outline).frame(height: 1)
            Toggle(isOn: Binding(get: { tunnel.isUp }, set: { value in
                if !model.controlAPIUnavailable { Task { await set(tunnel, value) } }
            })) {
                HStack(spacing: 8) {
                    Text("tunnels.enabled").font(Typo.titleMd).foregroundStyle(Theme.onSurface)
                    if busyID == tunnel.id { ProgressView().controlSize(.small) }
                }
            }
            .tint(Theme.success)
            .disabled(model.controlAPIUnavailable || busyID == tunnel.id)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stitchCard()
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(Typo.labelSm).foregroundStyle(Theme.onSurfaceVariant)
            Text(value).font(Typo.monoMd).foregroundStyle(Theme.onSurface)
        }
    }

    private func set(_ tunnel: Tunnel, _ up: Bool) async {
        busyID = tunnel.id
        defer { busyID = nil }
        _ = await model.setTunnel(tunnel.id, isUp: up)
    }
}
