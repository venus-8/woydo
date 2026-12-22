import SwiftUI

struct PolicyPickerSheet: View {
    @Environment(AppModel.self) private var model
    let client: RouterClient
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var error: String?

    private var policies: [Policy] { model.controlData?.policies ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("picker.title").font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                    Text(client.name).font(Typo.titleLg).foregroundStyle(Theme.onSurface).lineLimit(1)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.onSurface)
                        .frame(width: 36, height: 36).background(Theme.surfaceContainer, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("picker.close"))
            }
            ScrollView {
                VStack(spacing: 8) {
                    if model.controlAPIUnavailable {
                        Text(model.controlUnavailableMessage("picker.api_unavailable"))
                            .font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant)
                    } else {
                        Text("picker.warning")
                            .font(Typo.bodyMd).foregroundStyle(Theme.onWarningContainer)
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.warningContainer, in: RoundedRectangle(cornerRadius: Theme.radiusRow))
                        ForEach(policies) { policy in
                            Button { Task { await assign(policy) } } label: { option(policy) }
                                .buttonStyle(.plain).disabled(busy)
                        }
                        if busy { ProgressView(LocalizedStringKey("picker.applying")).font(Typo.bodyMd) }
                        if let error { Text(error).font(Typo.bodyMd).foregroundStyle(Theme.error) }
                    }
                }
            }
        }
        .padding(Theme.pageMargin)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.card.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(20)
        .task { if model.controlData == nil { await model.refreshControl() } }
    }

    private func option(_ policy: Policy) -> some View {
        let style = PolicyStyle(policy: policy.id)
        let current = currentPolicy == policy.id
        return HStack {
            Text(policy.name)
            if current { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if policy.id == "none" {
                    Text("policy.direct_exit")
                    Text("policy.no_tunnel").font(Typo.labelMd)
                } else {
                    Text(policy.tunnel ?? "")
                }
            }.font(Typo.monoMd)
        }
        .font(Typo.titleMd)
        .foregroundStyle(style.foreground)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(policy.id == "none" ? Theme.surfaceLow : style.background, in: RoundedRectangle(cornerRadius: Theme.radiusRow))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusRow).strokeBorder(current ? Theme.primary : (style.border ?? .clear), lineWidth: current ? 2 : 1))
    }

    private var currentPolicy: String { model.controlData?.bindings.first(where: { $0.mac == client.mac })?.policy ?? "none" }

    private func assign(_ policy: Policy) async {
        busy = true
        error = nil
        defer { busy = false }
        if await model.bind(mac: client.mac, policy: policy.id) { dismiss() }
        else { error = model.controlFailure?.details }
    }
}
