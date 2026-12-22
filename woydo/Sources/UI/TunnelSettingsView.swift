import SwiftUI

struct TunnelSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var language = "ru"
    let id: String
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let tunnel = model.tunnelConfig {
                    SectionTitle(title: L10n.format("tunnel.settings.title", locale: Locale(identifier: language), tunnel.id))
                    VStack(alignment: .leading, spacing: 12) {
                        if let addresses = tunnel.addresses {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("tunnel.addresses").font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                                ForEach(addresses, id: \.self) { CopyableValue(label: nil, value: $0) }
                            }
                        }
                        if let mtu = tunnel.mtu { LabeledValue(label: "MTU", value: "\(mtu)", mono: true) }
                        if let port = tunnel.listenPort { LabeledValue(label: L10n.string("tunnel.listen_port", language: language), value: "\(port)", mono: true) }
                        if tunnel.obfuscation == true { Pill(text: L10n.string("tunnel.obfuscation_enabled", language: language), foreground: Theme.onTertiaryContainer, background: Theme.tertiaryContainer) }
                        ForEach(tunnel.peers ?? []) { peer in
                            Rectangle().fill(Theme.outline).frame(height: 1)
                            LabeledValue(label: "Peer", value: peer.id, mono: true)
                            if let endpoint = peer.endpoint { CopyableValue(label: "Endpoint", value: endpoint) }
                            if let allowed = peer.allowedIPs {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("tunnel.allowed_ips").font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                                    ForEach(allowed, id: \.self) { CopyableValue(label: nil, value: $0) }
                                }
                            }
                            LabeledValue(label: L10n.string("tunnel.keepalive_handshake", language: language), value: "\(peer.keepalive ?? 0) с · \(peer.lastHandshakeAge.map { "\($0) с" } ?? "—")", mono: true)
                            LabeledValue(label: "RX / TX", value: "\(RU.bytes(peer.rxBytes)) / \(RU.bytes(peer.txBytes))", mono: true)
                        }
                    }.stitchCard()
                } else {
                    Text(model.tunnelConfigFailure?.details ?? L10n.string("tunnel.unavailable", language: language))
                        .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant).stitchCard()
                }
            }.padding(.horizontal, Theme.pageMargin).padding(.vertical, 16)
        }
        .task { await model.loadTunnelConfig(id) }
        .refreshable { await model.loadTunnelConfig(id) }
        .screenBackground()
    }
}
