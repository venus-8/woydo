import SwiftUI

struct PoliciesView: View {
    var showsHeader = true
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var language = "ru"

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader { AppHeader(title: model.overview?.board.model ?? L10n.string("router.fallback", language: language),
                      subtitle: model.connectedTo.isEmpty ? nil : model.connectedTo,
                      online: model.overview?.wanUp,
                      onRefresh: { Task { await model.refreshControl() } }) }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("policy.title").font(Typo.headlineLg).foregroundStyle(Theme.onSurface)
                        Text("policy.subtitle")
                            .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant)
                    }
                    if model.controlAPIUnavailable {
                        Text(model.controlUnavailableMessage("policy.api_unavailable"))
                            .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant).stitchCard()
                    }
                    if let failure = model.controlFailure { FailureLine(failure: failure) }
                    if let policies = model.controlData?.policies {
                        ForEach(policies) { policy in
                            Button { model.selectedScreen = "policy:\(policy.id)" } label: {
                                policyCard(policy)
                            }
                            .buttonStyle(.plain)
                        }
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

    private func policyCard(_ policy: Policy) -> some View {
        let bindings = model.controlData?.bindings.filter { $0.policy == policy.id } ?? []
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(policy.name).font(Typo.titleLg).foregroundStyle(Theme.onSurface)
                    Text(policy.id).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
                }
                Spacer()
                if let tunnel = model.controlData?.tunnels.first(where: { $0.id == policy.tunnel }) { TunnelStatePill(tunnel: tunnel) }
                else if policy.id == "none" { Pill(text: L10n.string("policy.direct_exit", language: language), foreground: Theme.onSurface, background: Theme.card, border: Theme.outline) }
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.onSurfaceVariant)
            }
            if let tunnel = policy.tunnel {
                Text("policy.tunnel \(tunnel)").font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
            }
            Rectangle().fill(Theme.outline).frame(height: 1)
            HStack(spacing: 4) { Text("\(bindings.count)"); Text(bindings.count == 1 ? "policy.device.one" : "policy.device.many") }
                .font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
            ForEach(bindings) { binding in
                HStack {
                    Text(binding.displayName).font(Typo.bodyLg).foregroundStyle(Theme.onSurface).lineLimit(1)
                    Spacer()
                    Text(binding.mac).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stitchCard()
    }

}

struct PolicyDetailView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var language = "ru"
    let id: String

    var body: some View {
        ScrollView {
            Group {
                if let policy = model.controlData?.policies.first(where: { $0.id == id }) {
                    policyDetail(policy)
                } else if model.controlLoading {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                } else {
                    Text(detailLabel(ru: "Политика не найдена или больше недоступна.", en: "This policy was not found or is no longer available.", es: "No se encontró esta política o ya no está disponible."))
                        .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant).stitchCard()
                }
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.vertical, 16)
        }
        .screenBackground()
        .task {
            if model.controlData == nil || model.controlData?.policies.contains(where: { $0.id == id }) == false {
                await model.refreshControl()
            }
        }
        .refreshable { await model.refreshControl() }
    }

    private func policyDetail(_ policy: Policy) -> some View {
        let bindings = model.controlData?.bindings.filter { $0.policy == policy.id } ?? []
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(policy.name).font(Typo.headlineMd).foregroundStyle(Theme.onSurface)
                Spacer()
                Text(policy.id).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
            }
            if policy.tunnel != nil || policy.ipv4 != nil || policy.mark != nil || policy.table != nil || policy.note?.isEmpty == false {
                VStack(alignment: .leading, spacing: 12) {
                    if let tunnel = policy.tunnel {
                        LabeledValue(label: detailLabel(ru: "Выходной интерфейс", en: "Exit interface", es: "Interfaz de salida"), value: tunnel, mono: true)
                        if let device = model.controlData?.tunnels.first(where: { $0.id == tunnel })?.device {
                            LabeledValue(label: detailLabel(ru: "Устройство", en: "Device", es: "Dispositivo"), value: device, mono: true)
                        }
                    }
                    if let ipv4 = policy.ipv4 {
                        LabeledValue(label: detailLabel(ru: "Флаг IPv4", en: "IPv4 flag", es: "Indicador IPv4"), value: String(ipv4))
                    }
                    if let mark = policy.mark { LabeledValue(label: "nftables mark", value: mark, mono: true) }
                    if let table = policy.table { LabeledValue(label: detailLabel(ru: "Таблица маршрутизации", en: "Routing table", es: "Tabla de rutas"), value: "\(table)", mono: true) }
                    if let note = policy.note, !note.isEmpty { LabeledValue(label: detailLabel(ru: "Описание", en: "Note", es: "Nota"), value: note) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .stitchCard()
            }

            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: detailLabel(ru: "Устройства", en: "Devices", es: "Dispositivos"), trailing: "\(bindings.count)")
                if bindings.isEmpty {
                    Text(detailLabel(ru: "Нет привязанных устройств", en: "No assigned devices", es: "No hay dispositivos asignados"))
                        .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant).stitchCard()
                } else {
                    RowCard {
                        ForEach(bindings) { binding in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(binding.displayName).font(Typo.titleMd).foregroundStyle(Theme.onSurface)
                                Text(binding.mac).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                        }
                    }
                }
            }
        }
    }

    private func detailLabel(ru: String, en: String, es: String) -> String {
        switch language { case "en": en; case "es": es; default: ru }
    }
}
