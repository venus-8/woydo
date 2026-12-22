import SwiftUI

struct ClientDetailView: View {
    let client: RouterClient
    let showPolicy: Bool
    @Environment(AppModel.self) private var model
    @AppStorage(DeviceTypeOverrides.storageKey) private var deviceTypes = ""
    @State private var showTypePicker = false
    @State private var showLocalAddresses = false
    @AppStorage("app.language") private var appLanguage = "ru"
    @State private var policyBusy = false
    @State private var policyError: String?
    @State private var policyExpanded = false
    @State private var policyTapFrames: [String: CGRect] = [:]
    @State private var showRename = false
    @State private var proposedName = ""
    @State private var renameError: AppModel.Failure?

    private var routerKey: String { DeviceTypeOverrides.router(model.address, https: model.https) }
    private var selectedType: DeviceType? { DeviceTypeOverrides.get(deviceTypes, router: routerKey, mac: client.mac) }
    private var deviceType: DeviceType { selectedType ?? DeviceType.inferred(client) }
    private var currentPolicy: String { model.controlData?.bindings.first(where: { $0.mac == client.mac })?.policy ?? client.policy ?? "none" }
    private func policyDropdown(maxHeight: CGFloat) -> some View {
        ScrollView(.vertical, showsIndicators: true) {
        VStack(spacing: 0) {
            ForEach(model.controlData?.policies ?? []) { policy in
                Button {
                    policyExpanded = false
                    Task { await assignPolicy(policy) }
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(policy.id == "none" ? text("policy.direct_exit") : policy.id).font(Typo.labelMd)
                            Text(policy.id == "none" ? text("policy.no_tunnel") : [policy.name, policy.tunnel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
                        }
                        Spacer(minLength: 0)
                        if currentPolicy == policy.id { Image(systemName: "checkmark").foregroundStyle(Theme.primary) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 9)
                }.buttonStyle(.plain).accessibilityIdentifier("client.policy.option.\(policy.id)")
            }
        }
        }.frame(height: min(maxHeight, CGFloat(model.controlData?.policies.count ?? 0) * 52))
        .frame(width: 224)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radiusCard))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusCard).strokeBorder(Theme.outline, lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 12, x: 0, y: 5)
        .background(GeometryReader { proxy in
            Color.clear.preference(key: PolicyTapFrames.self, value: ["detail-menu": proxy.frame(in: .named("detail-policy-surface"))])
        })
    }
    private var localIPv6: [String] {
        client.ipv6.filter { address in
            guard let bytes = IPAddress.bytes(address), bytes.count == 16 else { return false }
            return bytes[0] & 0xfe == 0xfc || (bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80)
        }
    }
    private var globalIPv6: [String] { client.ipv6.filter { !localIPv6.contains($0) } }
    private var wifiChannel: String? {
        guard let interface = client.wirelessInterface,
              let channel = model.clientsResult?.wirelessAccessPoints.first(where: { $0.id == interface })?.channel,
              !channel.isEmpty else { return nil }
        return "\(text("client.wifi.channel")) \(channel)"
    }
    private var wifiTitle: String {
        let parts = ["Wi-Fi", client.ssid].compactMap { $0?.isEmpty == false ? $0 : nil }
        return parts.joined(separator: " · ")
    }
    private func text(_ key: String) -> String { L10n.string(key, language: appLanguage) }

    @MainActor
    private func assignPolicy(_ policy: Policy) async {
        guard !policyBusy else { return }
        policyBusy = true
        policyError = nil
        defer { policyBusy = false }
        if !(await model.bind(mac: client.mac, policy: policy.id)) {
            policyError = model.controlFailure?.details
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: DeviceType.icon(for: client, override: selectedType)).font(.system(size: 24)).foregroundStyle(Theme.primary)
                            .frame(width: 56, height: 56).background(Theme.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.radiusRow))
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(client.name).font(Typo.headlineMd).foregroundStyle(Theme.onSurface)
                                if let binding = model.controlData?.bindings.first(where: { $0.mac == client.mac }) {
                                    Button {
                                        proposedName = binding.name == nil || binding.name == "-" ? client.name : binding.name!
                                        showRename = true
                                    } label: { Image(systemName: "pencil") }
                                    .disabled(model.controlData?.apiInstalled != true)
                                    .accessibilityLabel(Text("client.rename"))
                                }
                            }
                            CopyableValue(label: nil, value: client.mac, font: Typo.monoSm)
                        }
                    }
                    if let renameError { Text(renameError.details).font(Typo.bodyMd).foregroundStyle(Theme.error) }
                    Divider()
                    Button { showTypePicker = true } label: {
                        HStack {
                            Text(text("client.type.title"))
                            Spacer()
                            Text(deviceType.title(appLanguage)).foregroundStyle(Theme.onSurfaceVariant)
                            Image(systemName: "chevron.right").foregroundStyle(Theme.onSurfaceVariant)
                        }.font(Typo.bodyMd).foregroundStyle(Theme.onSurface).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    HStack {
                        Text(text("client.network_segment"))
                        Spacer()
                        Text(client.network ?? L10n.string("client.network.unknown", language: appLanguage)).foregroundStyle(Theme.onSurfaceVariant)
                    }.font(Typo.bodyMd)
                    if showPolicy {
                        VStack(spacing: 0) {
                        Button { withAnimation(.easeInOut(duration: 0.18)) { policyExpanded.toggle() } } label: {
                            HStack {
                                Text("client.exit_policy").font(Typo.bodyMd).foregroundStyle(Theme.onSurface)
                                Spacer()
                                if currentPolicy == "none" {
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("policy.direct_exit").font(Typo.labelMd)
                                        Text("policy.no_tunnel").font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
                                    }
                                } else { PolicyPill(policy: currentPolicy, expanded: policyExpanded) }
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(policyBusy || model.controlAPIUnavailable)
                        .accessibilityIdentifier("client.detail.policy")
                        .background(GeometryReader { proxy in
                            Color.clear.preference(key: PolicyTapFrames.self, value: ["detail-trigger": proxy.frame(in: .named("detail-policy-surface"))])
                        })
                        if let policyError { Text(policyError).font(Typo.bodyMd).foregroundStyle(Theme.error) }
                    }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).stitchCard()
                    .zIndex(policyExpanded ? 1 : 0)

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(text("client.addresses")).font(Typo.titleMd)
                        Spacer()
                        if client.ipv4.isEmpty && !client.ipv6.isEmpty { Text("IPv6-only").font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant) }
                    }
                    if client.ipv4.isEmpty {
                        row("client.ipv4", text("client.unassigned"))
                    } else {
                        ForEach(client.ipv4, id: \.self) { CopyableValue(label: "client.ipv4", value: $0) }
                    }
                    if !globalIPv6.isEmpty {
                        Text(text("client.ipv6_global")).font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                        ForEach(globalIPv6, id: \.self) { address in
                            CopyableValue(label: nil, value: address)
                        }
                    }
                    if !localIPv6.isEmpty {
                        Button { withAnimation { showLocalAddresses.toggle() } } label: {
                            HStack {
                                Text(text("client.ipv6_local") + " (\(localIPv6.count))")
                                Spacer()
                                Image(systemName: showLocalAddresses ? "chevron.up" : "chevron.down")
                            }.font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if showLocalAddresses {
                            ForEach(localIPv6, id: \.self) { CopyableValue(label: nil, value: $0) }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).stitchCard()


                if client.isWireless {
                    card(LocalizedStringKey(wifiTitle)) {
                        if let wifiChannel { Text(wifiChannel).font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant) }
                        row("client.signal", Formatting.signal(client.signal), mono: true)
                        row("client.tx_rate", Formatting.rate(client.txRate), mono: true)
                        row("client.rx_rate", Formatting.rate(client.rxRate), mono: true)
                        row("client.connected", client.connectedSeconds.map(RU.duration))
                    }
                } else { card("client.connection") { row(nil, L10n.string("client.connection.wired", language: appLanguage)) } }
                if let lease = client.leaseIPv4 {
                    card("client.dhcp_lease") {
                        CopyableValue(label: "client.address", value: lease)
                        row("client.expires_in", client.leaseExpires.map(RU.duration))
                    }
                }
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.vertical, 16)
        }
        .screenBackground()
        .coordinateSpace(name: "detail-policy-surface")
        .onPreferenceChange(PolicyTapFrames.self) { policyTapFrames = $0 }
        .overlay(alignment: .topLeading) {
            if policyExpanded, let trigger = policyTapFrames["detail-trigger"] {
                GeometryReader { proxy in
                    let availableHeight = max(0, proxy.size.height - 16)
                    let menuHeight = min(CGFloat(model.controlData?.policies.count ?? 0) * 52, availableHeight)
                    let bottomLimit = proxy.size.height - 8
                    let opensUp = trigger.maxY + menuHeight + 6 > bottomLimit
                    policyDropdown(maxHeight: availableHeight)
                        .offset(
                            x: min(max(8, trigger.maxX - 224), proxy.size.width - 232),
                            y: opensUp ? max(8, trigger.minY - menuHeight - 6) : trigger.maxY + 6
                        )
                        .zIndex(100)
                }
            }
        }
        .simultaneousGesture(SpatialTapGesture().onEnded { tap in
            guard policyExpanded else { return }
            let point = tap.location
            let trigger = policyTapFrames["detail-trigger"] ?? .null
            let menu = policyTapFrames["detail-menu"] ?? .null
            if !trigger.contains(point) && !menu.contains(point) { policyExpanded = false }
        })
        .navigationTitle(client.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { Task { await model.refreshClients() } } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel(Text("nav.refresh")) } }
        .sheet(isPresented: $showTypePicker) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(text("client.type.title")).font(Typo.titleLg).foregroundStyle(Theme.onSurface)
                        Spacer()
                        Button { showTypePicker = false } label: {
                            Image(systemName: "xmark").font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.onSurface).frame(width: 36, height: 36)
                                .background(Theme.surfaceContainer, in: Circle())
                        }
                        .accessibilityLabel(Text("picker.close"))
                        .accessibilityIdentifier("client.type.close")
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        typeOption(nil)
                        ForEach(DeviceType.allCases, id: \.self) { type in typeOption(type) }
                    }
                }
                .padding(Theme.pageMargin).background(Theme.card.ignoresSafeArea())
            }.presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showRename) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 16) {
                    Text("client.rename.message").font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant)
                    TextField("client.rename.placeholder", text: $proposedName)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(12).background(Theme.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.radiusRow))
                    Button("client.rename.save") { showRename = false; Task { await renameDevice() } }
                        .font(Typo.labelLg).foregroundStyle(Theme.onPrimary)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Theme.primary, in: RoundedRectangle(cornerRadius: Theme.radiusButton))
                    Spacer()
                }.padding(Theme.pageMargin).screenBackground()
                .navigationTitle(Text("client.rename.title")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("client.rename.cancel") { showRename = false } } }
            }.presentationDetents([.medium, .large])
        }
    }

    private func setType(_ type: DeviceType?) {
        deviceTypes = DeviceTypeOverrides.setting(type, in: deviceTypes, router: routerKey, mac: client.mac)
        showTypePicker = false
    }

    private func typeOption(_ type: DeviceType?) -> some View {
        Button { setType(type) } label: {
            HStack(spacing: 8) {
                if let type { Image(systemName: type.icon).foregroundStyle(Theme.primary) }
                Text(type?.title(appLanguage) ?? text("client.type.automatic"))
                    .font(Typo.labelMd).foregroundStyle(Theme.onSurface).lineLimit(1)
                Spacer(minLength: 0)
                if selectedType == type { Image(systemName: "checkmark").foregroundStyle(Theme.primary) }
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(Theme.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.radiusRow))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusRow).strokeBorder(Theme.outline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("client.type.option.\(type?.rawValue ?? "automatic")")
    }

    private func card<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(Typo.headline(16, .bold)).foregroundStyle(Theme.onSurface)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stitchCard()
    }

    @ViewBuilder
    private func row(_ title: String?, _ value: String?, mono: Bool = false) -> some View {
        if let value {
            if let title {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title)).font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                    Text(value).font(mono ? Typo.monoMd : Typo.bodyLg).foregroundStyle(Theme.onSurface).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            else { Text(value).font(Typo.monoMd).foregroundStyle(Theme.onSurface).textSelection(.enabled) }
        }
    }

    @MainActor
    private func renameDevice() async {
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.range(of: "^[A-Za-z0-9][A-Za-z0-9._-]{0,31}$", options: .regularExpression) != nil else {
            renameError = AppModel.Failure(.invalidDeviceName, key: "client.rename.validation")
            return
        }
        guard let policy = model.controlData?.bindings.first(where: { $0.mac == client.mac })?.policy else {
            renameError = AppModel.Failure(.renameUnavailable, key: "client.rename.unsupported")
            return
        }
        if await model.bind(mac: client.mac, policy: policy, name: name) { renameError = nil }
        else { renameError = model.controlFailure }
    }
}
