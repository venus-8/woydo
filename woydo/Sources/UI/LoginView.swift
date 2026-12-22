import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var showPassword = false
    @State private var gateways = DefaultGateway.Discovery(candidates: [], preferred: nil)
    @State private var showsGateways = false
    @State private var addressDraft = LoginAddressDraft()
    @AppStorage("app.language") private var language = "ru"

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                VStack(spacing: 16) {
                    header
                    gatewayCard
                    connectionForm
                    Spacer(minLength: 8)
                    Text(AppVersion.displayString)
                        .font(Typo.monoSm)
                        .foregroundStyle(Theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, Theme.pageMargin)
                .padding(.top, 16)
                .padding(.bottom, 8)
                .frame(minHeight: viewport.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .screenBackground()
        .alert("login.certificate.title", isPresented: Binding(
            get: { model.pendingCertificateTrust != nil },
            set: { if !$0 { model.cancelCertificateTrust() } }
        )) {
            Button("login.certificate.cancel", role: .cancel) { model.cancelCertificateTrust() }
            Button("login.certificate.trust", role: .destructive) {
                if let pending = model.pendingCertificateTrust {
                    model.beginCertificateTrustAcceptance()
                    Task { await model.trustPendingCertificate(pending) }
                }
            }
        } message: {
            if let pending = model.pendingCertificateTrust {
                Text("\(pending.router)\nSHA-256: \(pending.fingerprint)\n\(L10n.string("login.certificate.risk", locale: locale))")
            }
        }
        .task(id: model.address) {
            gateways = DefaultGateway.discover()
            if model.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                addressDraft = LoginAddressDraft(address: gateways.preferred?.address ?? "", https: model.https)
            } else {
                addressDraft = LoginAddressDraft(address: model.address, https: model.https)
                model.https = addressDraft.https
            }
        }
    }

    private var languageLabel: (String, String) {
        switch language {
        case "en": ("🇬🇧 EN", "English")
        case "es": ("🇪🇸 ES", "Español")
        case "ru": ("🇷🇺 RU", "Русский")
        default: (language.uppercased(), language)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Image(systemName: "wifi.router.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.onPrimaryContainer)
                    .frame(width: 56, height: 56)
                    .background(Theme.primaryContainer, in: RoundedRectangle(cornerRadius: Theme.radiusCard))
                    .accessibilityHidden(true)
                Spacer()
                Menu {
                    Picker("", selection: $language) {
                        Text(verbatim: "🇬🇧 English").tag("en")
                        Text(verbatim: "🇪🇸 Español").tag("es")
                        Text(verbatim: "🇷🇺 Русский").tag("ru")
                    }
                    .pickerStyle(.inline)
                } label: {
                    Text(verbatim: languageLabel.0)
                        .accessibilityLabel(Text(verbatim: L10n.string("settings.language", locale: locale)))
                        .accessibilityValue(Text(verbatim: languageLabel.1))
                }
                .menuIndicator(.visible)
                .font(Typo.labelMd)
                .foregroundStyle(Theme.onSurface)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.card, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Woydo").font(Typo.display).foregroundStyle(Theme.onSurface)
                Text(verbatim: "LuCI RPC · \(model.https ? "HTTPS" : "HTTP")")
                    .font(Typo.monoSm)
                    .foregroundStyle(Theme.onSurfaceVariant)
            }
        }
    }

    private var connectionForm: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                field("login.address") {
                    TextField("login.address", text: $addressDraft.host, prompt: Text("login.address.placeholder.full").foregroundStyle(Theme.onSurfaceVariant.opacity(0.6)))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(Typo.mono(14))
                        .onChange(of: addressDraft.host) { _, value in
                            addressDraft.updateHost(value)
                            model.https = addressDraft.https
                            model.refreshSelfSignedOption(address: addressDraft.composedAddress, https: addressDraft.https)
                        }
                }
                .frame(maxWidth: .infinity)
                .layoutPriority(1)
                field("login.port") {
                    TextField("login.port", text: $addressDraft.port, prompt: Text(verbatim: addressDraft.https ? "443" : "80"))
                        .keyboardType(.numberPad)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(Typo.mono(14))
                        .onChange(of: addressDraft.port) { _, _ in
                            model.refreshSelfSignedOption(address: addressDraft.composedAddress, https: addressDraft.https)
                        }
                }
                .frame(width: 96)
            }
            HStack(spacing: 12) {
                Text("login.protocol").font(Typo.labelLg).foregroundStyle(Theme.onSurface)
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    protocolOption("HTTPS", selected: model.https) { selectProtocol(true) }
                    protocolOption("HTTP", selected: !model.https) { selectProtocol(false) }
                }
                .padding(4)
                .background(Theme.surfaceContainer, in: RoundedRectangle(cornerRadius: Theme.radiusRow))
                .overlay(RoundedRectangle(cornerRadius: Theme.radiusRow).strokeBorder(Theme.outline, lineWidth: 1))
            }
            field("login.username") {
                TextField("login.username", text: $model.username, prompt: Text(""))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(Typo.mono(14))
            }
            field("login.password") {
                HStack {
                    Group {
                        if showPassword {
                            TextField("login.password", text: $model.password, prompt: Text(""))
                        } else {
                            SecureField("login.password", text: $model.password, prompt: Text(""))
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(Typo.mono(14))
                    Button { showPassword.toggle() } label: {
                        Image(systemName: showPassword ? "eye.slash" : "eye").foregroundStyle(Theme.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showPassword ? Text("login.password.hide") : Text("login.password.show"))
                }
            }
            if model.https {
                Button {
                    model.toggleSelfSignedTrust(address: addressDraft.composedAddress, https: model.https)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: model.allowSelfSigned ? "checkmark.square.fill" : "square")
                            .font(.system(size: 18))
                            .foregroundStyle(model.allowSelfSigned ? Theme.primary : Theme.onSurfaceVariant)
                        Text("login.self_signed")
                            .font(Typo.bodyMd)
                            .foregroundStyle(Theme.onSurfaceVariant)
                    }
                }
                .buttonStyle(.plain)
            }
            if let failure = model.loginFailure { FailureLine(failure: failure) }
            Button {
                submitLogin()
            } label: {
                HStack(spacing: 8) {
                    if model.isBusy { ProgressView().tint(Theme.onPrimary) } else {
                        Text("login.connect").font(Typo.body(15, .semibold))
                        Image(systemName: "arrow.right").font(.system(size: 14, weight: .semibold))
                    }
                }
                .foregroundStyle(Theme.onPrimary)
                .frame(maxWidth: .infinity).frame(height: 48)
                .background(Theme.primary, in: RoundedRectangle(cornerRadius: Theme.radiusButton))
            }
            .buttonStyle(.plain)
            .disabled(model.isBusy)
            Label("login.keychain", systemImage: "lock")
                .font(Typo.monoSm)
                .foregroundStyle(Theme.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
        .stitchCard(padding: 16)
    }

    private var highlightedGateway: DefaultGateway.Candidate? {
        gateways.candidates.first { $0.address == addressDraft.host } ?? gateways.preferred
    }

    private var gatewayCard: some View {
        VStack(spacing: 0) {
            if let gateway = highlightedGateway {
                gatewaySummary(gateway)
                Divider().overlay(Theme.outline)
            }
            if gateways.candidates.isEmpty {
                Button {
                    gateways = DefaultGateway.discover()
                    if let gateway = gateways.preferred {
                        addressDraft.host = gateway.address
                    }
                } label: {
                    Label("login.scan_gateway", systemImage: "dot.radiowaves.left.and.right")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .font(Typo.labelMd)
                .foregroundStyle(Theme.onSurfaceVariant)
            } else {
                gatewayListToggle
                if showsGateways {
                    ForEach(gateways.candidates) { gateway in
                        Divider().overlay(Theme.outline)
                        gatewayRow(gateway)
                    }
                }
            }
        }
        .stitchCard(padding: 0)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusCard))
    }

    private func gatewaySummary(_ gateway: DefaultGateway.Candidate) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.router.fill")
                .font(.system(size: 20))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("login.gateway.detected").font(Typo.labelMd)
                Text(verbatim: displayAddress(gateway))
                    .font(Typo.monoSm)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Button {
                selectGateway(gateway)
            } label: {
                Text("login.gateway.choose")
                    .font(Typo.labelMd)
                    .foregroundStyle(Theme.onSurface)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radiusButton))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radiusButton).strokeBorder(Theme.outline, lineWidth: 1))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(L10n.format("login.gateway.apply %@", locale: locale, displayAddress(gateway))))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .foregroundStyle(Theme.onSecondaryContainer)
        .background(Theme.secondaryContainer)
    }

    private var gatewayListToggle: some View {
        let hasIPv4 = gateways.candidates.contains { $0.family == .ipv4 }
        let hasIPv6 = gateways.candidates.contains { $0.family != .ipv4 }
        let families = [hasIPv6 ? "IPv6" : nil, hasIPv4 ? "IPv4" : nil].compactMap { $0 }.joined(separator: " / ")
        return Button {
            if showsGateways {
                showsGateways = false
            } else {
                gateways = DefaultGateway.discover()
                showsGateways = !gateways.candidates.isEmpty
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "dot.radiowaves.left.and.right")
                Text(L10n.format("login.gateway.all", locale: locale, String(gateways.candidates.count), families))
                    .multilineTextAlignment(.center)
                Image(systemName: showsGateways ? "chevron.up" : "chevron.down")
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .font(Typo.labelMd)
        .foregroundStyle(Theme.onSurfaceVariant)
        .accessibilityValue(showsGateways ? Text("login.gateway.expanded") : Text("login.gateway.collapsed"))
    }

    private func gatewayRow(_ gateway: DefaultGateway.Candidate) -> some View {
        let selected = gateway == highlightedGateway
        return Button {
            selectGateway(gateway)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(verbatim: gateway.family.rawValue)
                            .font(Typo.labelSm)
                            .foregroundStyle(selected ? Theme.onSecondaryContainer : Theme.onSurfaceVariant)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(selected ? Theme.secondaryContainer : Theme.surfaceContainer, in: Capsule())
                            .fixedSize()
                        Text(verbatim: displayAddress(gateway))
                            .font(Typo.monoSm)
                            .foregroundStyle(Theme.onSurface)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let interface = gateway.interface {
                        Text(verbatim: interface)
                            .font(Typo.monoSm)
                            .foregroundStyle(Theme.onSurfaceVariant)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.primary : Theme.onSurfaceVariant)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(selected ? Theme.surfaceLow : Theme.card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func displayAddress(_ gateway: DefaultGateway.Candidate) -> String {
        if gateway.family == .linkLocal {
            return gateway.address.replacingOccurrences(of: "%25", with: "%")
        }
        if gateway.family != .ipv4 { return String(gateway.address.dropFirst().dropLast()) }
        return gateway.address
    }

    private func selectGateway(_ gateway: DefaultGateway.Candidate) {
        addressDraft = LoginAddressDraft(address: gateway.address, https: addressDraft.https)
        showsGateways = false
    }

    private func protocolOption(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Typo.monoSm)
                .foregroundStyle(Theme.onSurface)
                .frame(minWidth: 56, minHeight: 32)
                .background(selected ? Theme.card : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func selectProtocol(_ isHTTPS: Bool) {
        addressDraft.selectProtocol(isHTTPS)
        model.https = addressDraft.https
        model.refreshSelfSignedOption(address: addressDraft.composedAddress, https: addressDraft.https)
    }

    private func submitLogin() {
        model.https = addressDraft.https
        model.address = addressDraft.composedAddress
        Task { await model.logIn() }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(LocalizedStringKey(label)).font(Typo.labelLg).foregroundStyle(Theme.onSurface)
            content()
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Theme.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.radiusRow))
                .overlay(RoundedRectangle(cornerRadius: Theme.radiusRow).strokeBorder(Theme.outline, lineWidth: 1))
        }
    }
}
