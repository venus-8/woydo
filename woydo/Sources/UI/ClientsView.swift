import SwiftUI

struct PolicyTapFrames: PreferenceKey {
    nonisolated(unsafe) static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue(), uniquingKeysWith: { $1 }) }
}

struct ClientsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var language = "ru"
    private var locale: Locale { Locale(identifier: ["ru", "en", "es"].contains(language) ? language : "ru") }
    @State private var search = ""
    @State private var filter: String?
    @State private var expandedPolicyMAC: String?
    @State private var policyBusyMAC: String?
    @State private var policyError: String?
    @State private var policyTapFrames: [String: CGRect] = [:]
    @AppStorage(DeviceTypeOverrides.storageKey) private var deviceTypes = ""

    private static let noPolicy = "\u{0}none"

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.detailPath) {
            VStack(spacing: 0) {
                AppHeader(title: model.overview?.board.model ?? L10n.string("router.fallback", language: language),
                          subtitle: model.connectedTo.isEmpty ? nil : model.connectedTo,
                          online: model.overview?.wanUp,
                          onRefresh: { Task { await model.refreshClients() } })
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let failure = model.clientsFailure { FailureLine(failure: failure) }
                        if let result = model.clientsResult {
                            intro(result)
                            if let policyError { Text(policyError).font(Typo.bodyMd).foregroundStyle(Theme.error) }
                            searchField
                            chips(result)
                            let list = visible(result)
                            if list.isEmpty {
                                Text("clients.not_found").font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant)
                                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                            } else {
                                RowCard {
                                    ForEach(list) { client in row(client) }
                                }
                            }
                            pbrServiceCard
                        } else if model.clientsFailure == nil {
                            ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                        }
                    }
                    .padding(.horizontal, Theme.pageMargin)
                    .padding(.vertical, 16)
                }
                .refreshable { await model.refreshClients() }
                .coordinateSpace(name: "clients-policy-surface")
                .onPreferenceChange(PolicyTapFrames.self) { policyTapFrames = $0 }
                .overlay(alignment: .topLeading) {
                    if let mac = expandedPolicyMAC,
                       let client = model.clientsResult?.clients.first(where: { $0.mac == mac }),
                       let trigger = policyTapFrames["trigger-\(mac)"] {
                        GeometryReader { proxy in
                            let availableHeight = max(0, proxy.size.height - 16)
                            let menuHeight = min(CGFloat(model.controlData?.policies.count ?? 0) * 52, availableHeight)
                            let bottomLimit = proxy.size.height - 8
                            let opensUp = trigger.maxY + menuHeight + 6 > bottomLimit
                            policyDropdown(for: client, selected: effectivePolicy(client), maxHeight: availableHeight)
                                .offset(
                                    x: min(max(8, trigger.maxX - 224), proxy.size.width - 232),
                                    y: opensUp ? max(8, trigger.minY - menuHeight - 6) : trigger.maxY + 6
                                )
                                .zIndex(100)
                        }
                    }
                }
                .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                    guard expandedPolicyMAC != nil else { return }
                    let point = tap.location
                    let trigger = policyTapFrames["trigger-\(expandedPolicyMAC!)"] ?? .null
                    let menu = policyTapFrames["menu-\(expandedPolicyMAC!)"] ?? .null
                    if !trigger.contains(point) && !menu.contains(point) { expandedPolicyMAC = nil }
                })
            }
            .screenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { mac in
                if let client = model.clientsResult?.clients.first(where: { $0.mac == mac }) {
                    ClientDetailView(client: client, showPolicy: model.controlData?.apiInstalled == true || (model.clientsResult?.policyAvailable ?? false))
                }
            }
            .task {
                if model.clientsResult == nil { await model.refreshClients() }
            }
        }
    }

    // MARK: Pieces

    private func intro(_ result: ClientsResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.format("clients.online_count", locale: locale, result.clients.count)).font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Theme.surfaceContainer, in: Capsule())
            Text("clients.title").font(Typo.headlineLg).foregroundStyle(Theme.onSurface)
            Text(model.controlData?.apiInstalled == true
                 ? L10n.string("clients.policy_hint", locale: locale)
                 : L10n.string("clients.network_hint", locale: locale))
                .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant)
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.onSurfaceVariant)
            TextField("", text: $search, prompt: Text("clients.search_prompt").foregroundStyle(Theme.onSurfaceVariant.opacity(0.7)))
                .font(Typo.bodyLg)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radiusCard))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusCard).strokeBorder(Theme.outline, lineWidth: 1))
    }

    private var pbrServiceCard: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.string("clients.pbr_service", locale: locale))
                    .font(Typo.titleMd).foregroundStyle(Theme.onSurface)
                Text(L10n.string("clients.pbr_restart_unavailable", locale: locale))
                    .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant)
            }
            Spacer(minLength: 0)
            Button {} label: {
                Text(L10n.string("clients.restart", locale: locale))
                    .font(Typo.labelMd)
                    .foregroundStyle(Theme.onSurfaceVariant)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Theme.surfaceContainer, in: RoundedRectangle(cornerRadius: Theme.radiusButton))
            }
            .disabled(true)
            .accessibilityHint(L10n.string("clients.pbr_restart_unavailable", locale: locale))
        }
        .padding(16)
        .background(Theme.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.radiusCard))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusCard).strokeBorder(Theme.outline, lineWidth: 1))
    }

    private func chips(_ result: ClientsResult) -> some View {
        let groups = chipGroups(result)
        return ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            FilterChip(title: L10n.format("clients.all_count", locale: locale, result.clients.count), selected: filter == nil) { filter = nil }
            ForEach(groups, id: \.key) { group in
                FilterChip(title: "\(group.title) · \(group.count)", selected: filter == group.key) { filter = group.key }
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ client: RouterClient) -> some View {
        let policy = effectivePolicy(client)
        return VStack(spacing: 0) {
        HStack(spacing: 12) {
            NavigationLink(value: client.mac) {
                HStack(spacing: 12) {
                    Image(systemName: DeviceType.icon(for: client, override: DeviceTypeOverrides.get(deviceTypes, router: DeviceTypeOverrides.router(model.address, https: model.https), mac: client.mac)))
                        .font(.system(size: 18)).foregroundStyle(Theme.onSurface)
                        .frame(width: 40, height: 40)
                        .background(Theme.surfaceLow, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.outline, lineWidth: 1))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(client.name).font(client.hasName ? Typo.titleMd : Typo.mono(14, .semibold))
                            .foregroundStyle(Theme.onSurface).lineLimit(1)
                        Text(subtitle(client)).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if model.controlData?.apiInstalled == true {
                Button { withAnimation(.easeInOut(duration: 0.18)) { expandedPolicyMAC = expandedPolicyMAC == client.mac ? nil : client.mac } } label: { policyPill(policy, expanded: expandedPolicyMAC == client.mac) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("client.policy.\(client.mac)")
                .disabled(policyBusyMAC != nil)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: PolicyTapFrames.self, value: ["trigger-\(client.mac)": proxy.frame(in: .named("clients-policy-surface"))])
                })
            }
        }
        }
        // The Stitch list uses compact rows so several clients remain visible above the tab bar.
        .padding(.horizontal, 12).padding(.vertical, 7)
        .zIndex(expandedPolicyMAC == client.mac ? 1 : 0)
    }

    private func policyDropdown(for client: RouterClient, selected: String?, maxHeight: CGFloat) -> some View {
        ScrollView(.vertical, showsIndicators: true) {
        VStack(spacing: 0) {
            ForEach(model.controlData?.policies ?? []) { option in
                Button {
                    policyError = nil
                    expandedPolicyMAC = nil
                    Task { await assignPolicy(option, to: client) }
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.id == "none" ? L10n.string("policy.direct_exit", locale: locale) : option.id).font(Typo.labelMd)
                            Text(option.id == "none" ? L10n.string("policy.no_tunnel", locale: locale) : [option.name, option.tunnel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
                        }
                        Spacer(minLength: 0)
                        if option.id == selected { Image(systemName: "checkmark").foregroundStyle(Theme.primary) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 9)
                }.buttonStyle(.plain).accessibilityIdentifier("client.policy.option.\(option.id)")
            }
        }
        }.frame(height: min(maxHeight, CGFloat(model.controlData?.policies.count ?? 0) * 52))
        .frame(width: 224)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radiusCard))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusCard).strokeBorder(Theme.outline, lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 12, x: 0, y: 5)
        .background(GeometryReader { proxy in
            Color.clear.preference(key: PolicyTapFrames.self, value: ["menu-\(client.mac)": proxy.frame(in: .named("clients-policy-surface"))])
        })
    }

    // MARK: Data

    private func effectivePolicy(_ client: RouterClient) -> String? {
        model.controlData?.bindings.first(where: { $0.mac == client.mac })?.policy ?? client.policy
    }

    @ViewBuilder
    private func policyPill(_ policy: String?, expanded: Bool) -> some View {
        let style = PolicyStyle(policy: policy)
        if policy == "none" {
            VStack(alignment: .trailing, spacing: 1) {
                HStack(spacing: 4) {
                    Pill(text: L10n.string("policy.direct_exit", locale: locale), foreground: style.foreground, background: style.background, border: style.border)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(style.foreground)
                }
                Text("policy.no_tunnel").font(Typo.labelSm).foregroundStyle(Theme.onSurfaceVariant)
            }
        } else {
            HStack(spacing: 4) {
                Pill(
                    text: policy.map(Formatting.policy) ?? L10n.string("status.no_policy", locale: locale),
                    foreground: style.foreground,
                    background: style.background,
                    border: style.border
                )
                Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(style.foreground)
            }
        }
    }

    @MainActor
    private func assignPolicy(_ policy: Policy, to client: RouterClient) async {
        guard policyBusyMAC == nil else { return }
        policyBusyMAC = client.mac
        defer { policyBusyMAC = nil }
        if await model.bind(mac: client.mac, policy: policy.id) {
            policyError = nil
        } else {
            policyError = model.controlFailure?.details
        }
    }

    private func subtitle(_ client: RouterClient) -> String {
        if let address = client.ipv6.first ?? client.ipv4.first { return address }
        return "\(client.mac) · \(client.isWireless ? (client.ssid ?? "Wi-Fi") : "LAN")"
    }

    private func key(_ client: RouterClient, policyMode: Bool) -> String {
        policyMode ? (effectivePolicy(client) ?? Self.noPolicy) : (client.network ?? "Unknown network")
    }

    private func title(forKey key: String, policyMode: Bool) -> String {
        if policyMode { return key == Self.noPolicy ? L10n.string("clients.no_policy", locale: locale) : Formatting.policy(key) }
        return key == "Unknown network" ? L10n.string("clients.unknown_network", locale: locale) : key
    }

    private func chipGroups(_ result: ClientsResult) -> [(key: String, title: String, count: Int)] {
        let policyMode = result.policyAvailable
        let counts = Dictionary(grouping: result.clients) { key($0, policyMode: policyMode) }.mapValues(\.count)
        return counts.keys.sorted { lhs, rhs in
            if lhs == Self.noPolicy || lhs == "Unknown network" { return false }
            if rhs == Self.noPolicy || rhs == "Unknown network" { return true }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }.map { (key: $0, title: title(forKey: $0, policyMode: policyMode), count: counts[$0] ?? 0) }
    }

    private func visible(_ result: ClientsResult) -> [RouterClient] {
        let policyMode = result.policyAvailable
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return result.clients.filter { client in
            if let filter, key(client, policyMode: policyMode) != filter { return false }
            guard !query.isEmpty else { return true }
            return client.name.lowercased().contains(query)
                || client.mac.contains(query)
                || (client.ipv4 + client.ipv6).contains { $0.lowercased().contains(query) }
        }
    }


}

struct ClientRow: View {
    let client: RouterClient
    let showPolicy: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(client.name).font(client.hasName ? Typo.titleMd : Typo.mono(14, .semibold))
            Text(client.connectionLabel).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
        }
    }
}
