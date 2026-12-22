import SwiftUI

struct TunnelStatePill: View {
    @Environment(\.locale) private var locale
    let tunnel: Tunnel
    var body: some View {
        let healthy = tunnel.isUp && (tunnel.lastHandshakeAge == nil || tunnel.lastHandshakeAge! < 180)
        if tunnel.isUp {
            Pill(text: healthy ? L10n.string("status.active", locale: locale) : L10n.string("status.stale", locale: locale),
                 foreground: healthy ? Theme.onSecondaryContainer : Theme.onWarningContainer,
                 background: healthy ? Theme.secondaryContainer : Theme.warningContainer)
        } else {
            Pill(text: L10n.string("status.off", locale: locale), foreground: Theme.onSurfaceVariant, background: Theme.surfaceContainer)
        }
    }
}

struct PolicyPill: View {
    @Environment(\.locale) private var locale
    let policy: String?
    var expanded = false
    var body: some View {
        let style = PolicyStyle(policy: policy)
        HStack(spacing: 4) {
            Pill(text: policy.map(Formatting.policy) ?? L10n.string("status.no_policy", locale: locale),
                 foreground: style.foreground, background: style.background, border: style.border)
            Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(style.foreground)
        }
    }
}
