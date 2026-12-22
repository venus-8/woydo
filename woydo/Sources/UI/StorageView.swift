import SwiftUI

struct StorageView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var language = "ru"
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(title: L10n.string("storage.title", language: language))
                if let overlay = model.storageMounts.first(where: { $0.mount == "/overlay" }) {
                    overlayCard(overlay)
                } else if !model.storageMounts.contains(where: { $0.mount == "/" }), let root = model.overview?.info.root {
                    diskCard(L10n.string("storage.root_partition", language: language), mount: "/", total: root.total, free: root.free)
                }

                let listedMounts = model.storageMounts.filter { $0.mount != "/overlay" }
                if !listedMounts.isEmpty {
                    HStack {
                        Text(mountPointsTitle).font(Typo.headlineMd).foregroundStyle(Theme.onSurface)
                        Spacer()
                        Text(mountCount(listedMounts.count)).font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                    }
                    .padding(.top, 4)
                }
                ForEach(listedMounts) { mount in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack { VStack(alignment: .leading, spacing: 3) { Text(mount.model ?? mount.device ?? mount.mount).font(Typo.titleMd).foregroundStyle(Theme.onSurface); Text(mount.mount).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant) }; Spacer(); if mount.usb == true { Pill(text: "USB", foreground: Theme.onTertiaryContainer, background: Theme.tertiaryContainer) } }
                        ProgressView(value: mount.total.map { Double(mount.used ?? 0) / Double(max(1, $0)) } ?? 0).tint(Theme.primary)
                        HStack { LabeledValue(label: L10n.string("storage.used", language: language), value: RU.bytes(mount.used), mono: true); LabeledValue(label: L10n.string("storage.free", language: language), value: RU.bytes(mount.avail), mono: true); LabeledValue(label: L10n.string("storage.total", language: language), value: RU.bytes(mount.total), mono: true) }
                        if let fs = mount.fstype { Text("\(fs) · \(mount.ro == true ? L10n.string("storage.read_only", language: language) : L10n.string("storage.write_available", language: language))").font(Typo.labelSm).foregroundStyle(Theme.onSurfaceVariant) }
                    }.stitchCard()
                }
                if let info = model.overview?.info {
                    if !model.storageMounts.contains(where: { $0.mount == "/" }), let root = info.root {
                        diskCard(L10n.string("storage.root_partition", language: language), mount: "/", total: root.total, free: root.free)
                    }
                    if !model.storageMounts.contains(where: { $0.mount == "/tmp" }), let tmp = info.tmp {
                        diskCard(L10n.string("storage.temporary", language: language), mount: "/tmp", total: tmp.total, free: tmp.free)
                    }
                }
                if let message = model.storageMessage { Text(message.details).font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant).stitchCard() }
            }.padding(.horizontal, Theme.pageMargin).padding(.vertical, 16)
        }
        .task { await model.loadStorage() }
        .refreshable { await model.loadStorage(); await model.refreshOverview() }
        .screenBackground()
    }

    private var mountPointsTitle: String {
        switch language {
        case "en": "Mount points"
        case "es": "Puntos de montaje"
        default: "Точки монтирования"
        }
    }

    private func mountCount(_ count: Int) -> String {
        switch language {
        case "en": return "\(count) \(count == 1 ? "mount" : "mounts")"
        case "es": return "\(count) puntos"
        default:
            let lastTwo = count % 100
            let noun: String
            if (11...14).contains(lastTwo) {
                noun = "точек"
            } else {
                switch count % 10 {
                case 1: noun = "точка"
                case 2...4: noun = "точки"
                default: noun = "точек"
                }
            }
            return "\(count) \(noun)"
        }
    }

    private func overlayCard(_ mount: StorageReply.Mount) -> some View {
        let total = mount.total ?? 0
        let used = mount.used ?? 0
        let percent = total > 0 ? Int((Double(used) / Double(total) * 100).rounded()) : 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "internaldrive.fill").foregroundStyle(Theme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(overlayTitle).font(Typo.titleLg).foregroundStyle(Theme.onSurface)
                    Text(mount.mount).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant)
                }
                Spacer()
                Text("\(percent)%").font(Typo.headlineMd).foregroundStyle(Theme.primary)
            }
            ProgressView(value: total > 0 ? Double(used) / Double(total) : 0).tint(Theme.primary)
            HStack {
                LabeledValue(label: L10n.string("storage.used", language: language), value: RU.bytes(mount.used), mono: true)
                LabeledValue(label: L10n.string("storage.free", language: language), value: RU.bytes(mount.avail), mono: true)
                LabeledValue(label: L10n.string("storage.total", language: language), value: RU.bytes(mount.total), mono: true)
            }
            if let device = mount.device, !device.isEmpty {
                Text([mount.fstype, device].compactMap { $0 }.joined(separator: " · "))
                    .font(Typo.labelSm).foregroundStyle(Theme.onSurfaceVariant)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stitchCard()
    }

    private var overlayTitle: String {
        switch language {
        case "en": "Built-in storage"
        case "es": "Almacenamiento interno"
        default: "Встроенная память"
        }
    }

    private func diskCard(_ title: String, mount: String, total: Int?, free: Int?) -> some View {
        let t = Int64(total ?? 0) * 1024, f = Int64(free ?? 0) * 1024
        return VStack(alignment: .leading, spacing: 10) { HStack { Text(title).font(Typo.titleMd); Spacer(); Text(mount).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant) }; ProgressView(value: t > 0 ? Double(t - f) / Double(t) : 0).tint(Theme.primary); HStack { LabeledValue(label: L10n.string("storage.occupied", language: language), value: RU.bytes(t - f), mono: true); LabeledValue(label: L10n.string("storage.free", language: language), value: RU.bytes(f), mono: true); LabeledValue(label: L10n.string("storage.total", language: language), value: RU.bytes(t), mono: true) } }.foregroundStyle(Theme.onSurface).stitchCard()
    }
}
