import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var appLanguage = "ru"
    private var locale: Locale { Locale(identifier: ["ru", "en", "es"].contains(appLanguage) ? appLanguage : "ru") }

    var body: some View {
        Group {
            switch model.phase {
            case .launching:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).screenBackground()
            case .loggedOut:
                LoginView()
            case .ready:
                VStack(spacing: 0) {
                    if let warning = model.credentialWarning {
                        FailureLine(failure: warning)
                            .padding(.horizontal, Theme.pageMargin)
                            .padding(.top, 8)
                    }
                    MainTabs()
                }
            }
        }
        .environment(\.locale, locale)
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var appLanguage = "ru"
    private enum NetworkSection: String, CaseIterable, Identifiable {
        case wifi, ports, tunnels, policies
        var id: String { rawValue }
        var titleKey: String { "network.section.\(rawValue)" }
    }

    private var locale: Locale {
        Locale(identifier: ["ru", "en", "es"].contains(appLanguage) ? appLanguage : "ru")
    }

    var body: some View {
        @Bindable var model = model
        Group {
            if let screen = model.selectedScreen {
                VStack(spacing: 0) {
                    AppHeader(title: screenTitle(screen), subtitle: nil, online: nil, onRefresh: refreshAction(for: screen))
                    Button { model.selectedScreen = nil } label: { Label("root.back", systemImage: "arrow.left").font(Typo.labelMd).foregroundStyle(Theme.primary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.pageMargin).padding(.vertical, 8) }.buttonStyle(.plain)
                    if screen == "settings" { SettingsView() }
                    else if screen == "monitor" { MonitorView() }
                    else if screen == "storage" { StorageView() }
                    else if screen == "ports" {
                        if let devices = model.networkDevices {
                            NetworkPortsView(devices: devices)
                        } else if let message = model.networkDevicesMessage {
                            Text(message.details).font(Typo.bodyMd).foregroundStyle(Theme.onErrorContainer).padding(Theme.pageMargin)
                        } else {
                            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    else if screen.hasPrefix("tunnel:") { TunnelSettingsView(id: String(screen.dropFirst(7))) }
                    else if screen.hasPrefix("policy:") { PolicyDetailView(id: String(screen.dropFirst(7))) }
                }
            } else { switch model.selectedTab {
            case .router: RouterView()
            case .clients: ClientsView()
            case .networks: networksView
            case .settings:
                VStack(spacing: 0) {
                    AppHeader(
                        title: model.overview?.board.model ?? L10n.string("router.fallback", locale: locale),
                        subtitle: nil,
                        online: model.overview?.wanUp,
                        onRefresh: { Task { await model.refreshOverview() } }
                    )
                    SettingsView()
                }
            } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomBar(
                selection: model.selectedTab,
                settingsSelected: false,
                onSelectTab: { tab in
                    model.selectedTab = tab
                    model.selectedScreen = nil
                },
                onSettings: { model.selectedTab = .settings; model.selectedScreen = nil }
            )
        }
        .environment(\.locale, locale)
        .screenBackground()
        .task(id: model.selectedScreen) {
            if model.selectedScreen == "ports" { await model.loadNetworkPorts() }
        }
    }

    @ViewBuilder private var networksView: some View {
        @Bindable var model = model
        let networkSection = NetworkSection(rawValue: model.selectedNetworkSection) ?? .wifi
        VStack(spacing: 0) {
            AppHeader(title: model.overview?.board.model ?? L10n.string("router.fallback", language: appLanguage),
                      subtitle: model.connectedTo.isEmpty ? nil : model.connectedTo,
                      online: model.overview?.wanUp,
                      onRefresh: { Task { await model.refreshControl() } })
            Picker("network.title", selection: $model.selectedNetworkSection) {
                ForEach(NetworkSection.allCases) { section in
                    Text(LocalizedStringKey(section.titleKey)).tag(section.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Theme.pageMargin)
            .padding(.vertical, 10)

            switch networkSection {
            case .wifi: WiFiNetworksView()
            case .ports:
                if let devices = model.networkDevices { NetworkPortsView(devices: devices) }
                else if let message = model.networkDevicesMessage {
                    Text(message.details).font(Typo.bodyMd).foregroundStyle(Theme.onErrorContainer).padding(Theme.pageMargin)
                } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            case .tunnels: TunnelsView(showsHeader: false)
            case .policies: PoliciesView(showsHeader: false)
            }
        }
        .task(id: model.selectedNetworkSection) {
            if networkSection == .ports { await model.loadNetworkPorts() }
        }
    }

    private func refreshAction(for screen: String) -> (() -> Void)? {
        if screen == "storage" { return { Task { await model.loadStorage() } } }
        if screen == "ports" { return { Task { await model.loadNetworkPorts() } } }
        if screen.hasPrefix("tunnel:") {
            let id = String(screen.dropFirst(7))
            return { Task { await model.loadTunnelConfig(id) } }
        }
        if screen.hasPrefix("policy:") { return { Task { await model.refreshControl() } } }
        return nil
    }

    private func screenTitle(_ screen: String) -> String {
        let key: String
        switch screen {
        case "monitor": key = "root.monitor"
        case "storage": key = "root.storage"
        case "settings": key = "root.settings"
        case "ports": key = "network.title"
        case let value where value.hasPrefix("policy:"):
            return model.controlData?.policies.first(where: { $0.id == String(value.dropFirst(7)) })?.name
                ?? L10n.string("policy.title", locale: locale)
        default: key = "root.tunnel_settings"
        }
        return L10n.string(key, locale: locale)
    }
}

/// One plain error line; the raw error appears on tap.
struct FailureLine: View {
    let failure: AppModel.Failure
    @State private var showRaw = false

    var body: some View {
        Button {
            showRaw.toggle()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Label(failure.summary, systemImage: "exclamationmark.triangle")
                    .font(Typo.bodyMd)
                    .foregroundStyle(Theme.onErrorContainer)
                if showRaw, let raw = failure.raw {
                    Text(raw)
                        .font(Typo.monoSm)
                        .foregroundStyle(Theme.onErrorContainer.opacity(0.8))
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Theme.errorContainer, in: RoundedRectangle(cornerRadius: Theme.radiusRow))
        }
        .buttonStyle(.plain)
    }
}
