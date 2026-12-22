import SwiftUI

struct MonitorView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("app.language") private var language = "ru"
    @Environment(\.scenePhase) private var scenePhase
    @State private var showTop = false
    @State private var selectedInterface: String?
    private var locale: Locale { Locale(identifier: ["ru", "en", "es"].contains(language) ? language : "ru") }
    private var interfaces: [String] {
        let names = model.monitorInterfaceNames
        guard let wan = model.overview?.wanDevice, names.contains(wan) else { return names }
        return [wan] + names.filter { $0 != wan }
    }
    private var activeInterface: String? {
        if let selectedInterface, interfaces.contains(selectedInterface) { return selectedInterface }
        return interfaces.first
    }
    private var activeHistory: [MonitorTrafficPoint] {
        activeInterface.flatMap { model.monitorTrafficByInterface[$0] } ?? []
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    SectionTitle(title: L10n.string("monitor.title", locale: locale))
                    Spacer(minLength: 4)
                    Pill(text: localized("Live · 3 с", "Live · 3 s", "Live · 3 s"), foreground: Theme.onSecondaryContainer, background: Theme.secondaryContainer)
                }
                if let info = model.monitorInfo {
                    SectionTitle(title: L10n.string("router.resources", locale: locale))
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        let load = (info.load ?? []).prefix(3).map { String(format: "%.2f", Double($0) / 65536) }.joined(separator: " · ")
                        let loadCaption = L10n.format("monitor.load %@", locale: locale, load)
                        MetricCard(title: "CPU", icon: "cpu", value: model.monitorHistory.last?.cpu.map { String(format: "%.0f", $0) } ?? "—", unit: "%", caption: loadCaption)
                        let memory = info.memory
                        let total = memory?.total ?? 0
                        let used = total - (memory?.available ?? memory?.free ?? 0)
                        MetricCard(title: L10n.string("monitor.ram", language: language), icon: "memorychip", value: total > 0 ? RU.bytes(Int64(used)) : "—", caption: total > 0 ? L10n.string("monitor.of", language: language) + " \(RU.bytes(Int64(total)))" : "—")
                        if let stats = model.monitorStats {
                            MetricCard(title: L10n.string("monitor.connections", language: language), icon: "point.3.connected.trianglepath.dotted", value: stats.conntrack?.count.map(String.init) ?? "—", caption: L10n.string("monitor.of", language: language) + " \(stats.conntrack?.max.map(String.init) ?? "—")")
                            MetricCard(title: L10n.string("monitor.temperature", language: language), icon: "thermometer.medium", value: stats.temps?.first.map { String(format: "%.1f", $0.celsius) } ?? "—", unit: stats.temps?.isEmpty == false ? "°C" : nil, caption: stats.temps?.first?.zone ?? L10n.string("monitor.temperature_unavailable", language: language))
                        }
                    }
                    if let error = model.monitorError { unavailable(error.details) }
                    trafficSection
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(24)
                    if let error = model.monitorError { unavailable(error.details) }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SectionTitle(title: L10n.string("monitor.connections", locale: locale))
                        Spacer()
                        Text(L10n.string("monitor.requested", locale: locale)).font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
                    }
                    Button {
                        showTop.toggle()
                        if showTop { Task { await model.loadConnTop() } }
                    } label: {
                        Label(showTop ? localized("Скрыть топ соединений", "Hide top connections", "Ocultar conexiones principales") : L10n.string("monitor.top_button", locale: locale), systemImage: showTop ? "chevron.up" : "list.number")
                            .font(Typo.titleMd).frame(maxWidth: .infinity, minHeight: 48).stitchCard(padding: 12)
                    }
                    .buttonStyle(.plain)
                    if showTop {
                        if let top = model.connTopData?.topSrc {
                            RowCard { ForEach(top, id: \.src) { row in HStack { LabeledValue(label: row.src, value: "\(row.count)", mono: true) }.padding(14) } }
                        } else if let failure = model.connTopFailure {
                            unavailable(failure.details)
                        } else { unavailable("monitor.top_unavailable") }
                    }
                }

                SectionTitle(title: "monitor.dns64_nat64")
                if let data = model.circle6Data {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack { Text("DNS64").font(Typo.titleMd); Spacer(); StatusPill(isUp: data.dns64?.running == true) }
                        if let dns = data.dns64 { LabeledValue(label: L10n.string("monitor.uptime_rss", language: language), value: "\(dns.uptimeS.map(RU.duration) ?? "—") · \(dns.rssKB.map { "\($0) КБ" } ?? "—")", mono: true) }
                        ForEach(data.nat64?.instances ?? []) { instance in
                            Rectangle().fill(Theme.outline).frame(height: 1)
                            HStack { VStack(alignment: .leading) { Text(instance.instance).font(Typo.titleMd); Text(instance.policy ?? "—").font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant) }; Spacer(); StatusPill(isUp: instance.running == true) }
                            LabeledValue(label: L10n.string("monitor.uptime_rss_tun", language: language), value: "\(instance.uptimeS.map(RU.duration) ?? "—") · \(instance.rssKB.map { "\($0) КБ" } ?? "—") · \(RU.bytes(instance.rxBytes)) / \(RU.bytes(instance.txBytes))", mono: true)
                        }
                    }.stitchCard()
                } else if let failure = model.circle6Failure {
                    unavailable(failure.details)
                } else { unavailable("monitor.dns_status_unavailable") }
            }.padding(.horizontal, Theme.pageMargin).padding(.vertical, 16)
        }
        .task(id: scenePhase) {
            model.resetMonitorSamples()
            guard scenePhase == .active else { return }
            while !Task.isCancelled { await model.pollMonitor(); try? await Task.sleep(for: .seconds(3)) }
        }
        .onDisappear { model.resetMonitorSamples() }
        .screenBackground()
    }

    private var trafficSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !interfaces.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(interfaces, id: \.self) { name in
                            let selected = activeInterface == name
                            Button { selectedInterface = name } label: {
                                Text(name == model.overview?.wanDevice ? "WAN" : name)
                                    .font(Typo.labelMd)
                                    .foregroundStyle(selected ? Theme.onPrimary : Theme.onSurface)
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(selected ? Theme.primary : Theme.card, in: Capsule())
                                    .overlay(Capsule().strokeBorder(selected ? Theme.primary : Theme.outline, lineWidth: 1))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(L10n.string("monitor.traffic", locale: locale) + " · " + (activeInterface ?? "—"))
                            .font(Typo.titleMd).foregroundStyle(Theme.onSurface).lineLimit(1)
                        Spacer(minLength: 8)
                        HStack(spacing: 8) {
                            trafficLegend("RX", color: Theme.primary)
                            trafficLegend("TX", color: Theme.tertiary)
                        }
                    }
                        if let latest = activeInterface.flatMap({ model.monitorCurrentTrafficByInterface[$0] }) {
                        HStack(spacing: 16) {
                            Text("↓ \(RU.bytes(Int64(latest.rx)))\(L10n.string("router.rate_suffix", locale: locale))").foregroundStyle(Theme.onSurface)
                            Text("↑ \(RU.bytes(Int64(latest.tx)))\(L10n.string("router.rate_suffix", locale: locale))").foregroundStyle(Theme.onSurfaceVariant)
                        }.font(Typo.monoMd)
                    }
                    if !activeHistory.isEmpty {
                        TrafficGraph(rx: activeHistory.map(\.rx), tx: activeHistory.map(\.tx))
                    } else {
                        Text(localized("Ожидание данных интерфейса", "Waiting for interface data", "Esperando datos de interfaz")).font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant)
                    }
                }.stitchCard(padding: 16)
            } else {
                SectionTitle(title: L10n.string("monitor.traffic", locale: locale))
                unavailable(localized("Нет данных сетевых интерфейсов", "No network interface data", "No hay datos de interfaces de red"))
            }
        }
    }

    private func trafficLegend(_ title: String, color: Color) -> some View {
        HStack(spacing: 4) { Circle().fill(color).frame(width: 8, height: 8); Text(title) }
            .font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
    }

    private func localized(_ ru: String, _ en: String, _ es: String) -> String {
        switch language { case "en": en; case "es": es; default: ru }
    }

    private func unavailable(_ key: LocalizedStringKey) -> some View { Text(key).font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant).frame(maxWidth: .infinity, alignment: .leading).stitchCard() }
    private func unavailable(_ text: String) -> some View { Text(text).font(Typo.bodyMd).foregroundStyle(Theme.onSurfaceVariant).frame(maxWidth: .infinity, alignment: .leading).stitchCard() }
}

private struct StatusPill: View {
    @Environment(\.locale) private var locale
    let isUp: Bool
    var body: some View { Pill(text: isUp ? L10n.string("monitor.running", locale: locale) : L10n.string("monitor.stopped", locale: locale), foreground: isUp ? Theme.onSecondaryContainer : Theme.onErrorContainer, background: isUp ? Theme.secondaryContainer : Theme.errorContainer) }
}

private struct TrafficGraph: View {
    let rx: [Double]
    let tx: [Double]
    private var peak: Double { max((rx + tx).max() ?? 1, 1) }
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Path { path in
                    for y in [0.25, 0.7] {
                        let pointY = proxy.size.height * y
                        path.move(to: CGPoint(x: 0, y: pointY))
                        path.addLine(to: CGPoint(x: proxy.size.width, y: pointY))
                    }
                }.stroke(Theme.outline, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                trafficPath(rx, size: proxy.size).stroke(Theme.primary, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                trafficPath(tx, size: proxy.size).stroke(Theme.tertiary, style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
            }
        }.frame(height: 64).accessibilityLabel(Text("monitor.traffic"))
    }

    private func trafficPath(_ values: [Double], size: CGSize) -> Path {
        Path { path in
            guard values.count > 1 else { return }
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: size.width * CGFloat(index) / CGFloat(values.count - 1), y: size.height * (1 - CGFloat(value / peak)))
                index == 0 ? path.move(to: point) : path.addLine(to: point)
            }
        }
    }
}
