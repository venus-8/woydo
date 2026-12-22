import SwiftUI
import UIKit

// Design tokens and shared components for the app.
// Fonts: Plus Jakarta Sans (headline), Rubik (body), Red Hat Mono (addresses, metrics); all SIL OFL,
// bundled in Resources/Fonts and registered through UIAppFonts in Info.plist.
// Icons: Material Symbols mapped to SF Symbols (router -> wifi.router, devices -> laptopcomputer.and.iphone,
// tune -> slider.horizontal.3, refresh -> arrow.clockwise, search -> magnifyingglass, expand_more -> chevron.down,
// visibility -> eye, arrow_forward -> arrow.right, close -> xmark, lock -> lock).

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

enum Theme {
    static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }

    static let background = color(0xF4F6F9, 0x0B0F17)
    static let card = color(0xFFFFFF, 0x1E293B)
    static let surfaceLow = color(0xF8FAFC, 0x162032)
    static let surfaceContainer = color(0xF1F5F9, 0x283548)
    static let surfaceHigh = color(0xE2E8F0, 0x334155)
    static let outline = color(0xE2E8F0, 0x334155)
    static let onSurface = color(0x0F172A, 0xF1F5F9)
    static let onSurfaceVariant = color(0x475569, 0x9FACBF)

    static let primary = color(0x1D4ED8, 0x93C5FD)
    static let tertiary = color(0x4338CA, 0xA5B4FC)
    static let onPrimary = color(0xFFFFFF, 0x1E3A8A)
    static let primaryContainer = color(0x1E40AF, 0x1D4ED8)
    static let onPrimaryContainer = color(0xEFF6FF, 0xEFF6FF)

    static let secondaryContainer = color(0xD1FAE5, 0x065F46)
    static let onSecondaryContainer = color(0x065F46, 0xD1FAE5)
    static let tertiaryContainer = color(0xE0E7FF, 0x3730A3)
    static let onTertiaryContainer = color(0x312E81, 0xE0E7FF)

    static let success = color(0x15803D, 0x4ADE80)
    static let warning = color(0xB45309, 0xFBBF24)
    static let warningContainer = color(0xFEF3C7, 0x78350F)
    static let onWarningContainer = color(0x78350F, 0xFEF3C7)
    static let error = color(0xB91C1C, 0xFCA5A5)
    static let errorContainer = color(0xFEE2E2, 0x991B1B)
    static let onErrorContainer = color(0x7F1D1D, 0xFEE2E2)

    static let pageMargin: CGFloat = 20
    static let radiusCard: CGFloat = 16
    static let radiusRow: CGFloat = 12
    static let radiusButton: CGFloat = 10
}

enum Typo {
    /// Plus Jakarta Sans has no Cyrillic: Latin display text and numbers only.
    static func latinHeadline(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { .custom("Plus Jakarta Sans", size: size).weight(weight) }
    /// Russian headlines: Rubik (the design's Cyrillic face) in the headline weights.
    static func headline(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { .custom("Rubik", size: size).weight(weight == .bold ? .semibold : weight) }
    static func body(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .custom("Rubik", size: size).weight(weight) }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .custom("Red Hat Mono", size: size).weight(weight).monospacedDigit() }

    static let display = latinHeadline(30)
    static let headlineLg = headline(24)
    static let headlineMd = headline(20, .semibold)
    static let titleLg = body(18, .semibold)
    static let titleMd = body(15, .semibold)
    static let bodyLg = body(15)
    static let bodyMd = body(13)
    static let labelLg = body(13, .medium)
    static let labelMd = body(12, .medium)
    static let labelSm = body(11, .medium)
    static let monoMd = mono(13)
    static let monoSm = mono(11)
}

extension View {
    /// White tonal card with a 1px outline.
    func stitchCard(padding: CGFloat = 16, radius: CGFloat = Theme.radiusCard) -> some View {
        self.padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.outline, lineWidth: 1))
    }

    func screenBackground() -> some View {
        background(Theme.background.ignoresSafeArea())
    }
}

/// Sticky top bar: icon tile, title with optional status dot, mono subtitle, round action button.
struct AppHeader: View {
    @Environment(AppModel.self) private var model
    var title: String
    var subtitle: String?
    var online: Bool?
    var onRefresh: (() -> Void)?

    var body: some View {
        let board = model.overview?.board
        let isRouterHeader = title == board?.model
        let hostKey = (try? AddressNormalizer.normalize(model.address, https: model.https).hostPort) ?? model.address
        let savedName = UserDefaults.standard.string(forKey: "router.displayName.\(hostKey)")
        let headerTitle = isRouterHeader ? (savedName?.isEmpty == false ? savedName! : (board?.hostname ?? board?.model ?? title)) : title
        let release = board?.release?.version.map { "OpenWrt \($0)" }
        let headerSubtitle = isRouterHeader
            ? [release, board?.model].compactMap { $0 }.joined(separator: " · ")
            : subtitle
        HStack(spacing: 12) {
            Image(systemName: "wifi.router.fill")
                .font(.system(size: 20))
                .foregroundStyle(Theme.onPrimaryContainer)
                .frame(width: 40, height: 40)
                .background(Theme.primaryContainer, in: RoundedRectangle(cornerRadius: Theme.radiusRow))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(headerTitle).font(Typo.titleMd).foregroundStyle(Theme.onSurface).lineLimit(1)
                    if let online { Circle().fill(online ? Theme.success : Theme.error).frame(width: 8, height: 8) }
                }
                if let headerSubtitle, !headerSubtitle.isEmpty { Text(headerSubtitle).font(Typo.monoSm).foregroundStyle(Theme.onSurfaceVariant).lineLimit(1) }
            }
            Spacer(minLength: 8)
            if let onRefresh {
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.onSurface)
                        .frame(width: 40, height: 40)
                        .background(Theme.card, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("nav.refresh"))
            }
        }
        .padding(.horizontal, Theme.pageMargin)
        .padding(.vertical, 12)
        .background(Theme.background)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.outline).frame(height: 1) }
    }
}

/// Fixed bottom navigation: icon over label, selected item in primary.
struct BottomBar: View {
    var selection: AppTab
    var settingsSelected: Bool
    var onSelectTab: (AppTab) -> Void
    var onSettings: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("app.language") private var appLanguage = "ru"

    private var navigationLabelFont: Font {
        .custom("Rubik", size: 12, relativeTo: .caption).weight(.medium)
    }

    private typealias Item = (tab: AppTab, title: String, icon: String, filled: String)

    private let items: [Item] = [
        (.router, "nav.router", "wifi.router", "wifi.router.fill"),
        (.clients, "nav.clients", "laptopcomputer.and.iphone", "laptopcomputer.and.iphone"),
        (.networks, "nav.networks", "point.3.connected.trianglepath.dotted", "point.3.connected.trianglepath.dotted"),
        (.settings, "nav.settings", "gearshape", "gearshape.fill"),
    ]

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(items, id: \.tab) { tabButton($0) }
                        }
                    }
                    .onAppear { proxy.scrollTo(selectedNavigationID, anchor: .leading) }
                    .onChange(of: selectedNavigationID) { _, id in
                        withAnimation { proxy.scrollTo(id, anchor: .leading) }
                    }
                }
            } else {
                HStack(spacing: 2) {
                    ForEach(items, id: \.tab) { tabButton($0) }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(Theme.card.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Theme.outline).frame(height: 1) }
    }

    private func tabButton(_ item: Item) -> some View {
        let selected = !settingsSelected && selection == item.tab
        return Button { onSelectTab(item.tab) } label: {
            VStack(spacing: 2) {
                Image(systemName: selected ? item.filled : item.icon).font(.system(size: 20)).frame(height: 24)
                Text(LocalizedStringKey(tabTitleKey(item)))
                    .font(navigationLabelFont)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.72)
                    .allowsTightening(true)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(selected ? Theme.primary : Theme.onSurfaceVariant)
            .frame(width: dynamicTypeSize.isAccessibilitySize ? 240 : nil)
            .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? nil : .infinity)
            .padding(.vertical, 6)
            .background(selected ? Theme.primary.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: Theme.radiusButton))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(item.title)))
        .id(navigationID(item.tab))
    }

    private func navigationID(_ tab: AppTab) -> String { "nav-\(tab.rawValue)" }

    private func tabTitleKey(_ item: Item) -> String {
        dynamicTypeSize.isAccessibilitySize && appLanguage == "es" && item.tab == .clients
            ? "nav.clients.compact"
            : item.title
    }

    private var selectedNavigationID: String {
        navigationID(selection)
    }
}

/// Rounded status pill / policy chip.
struct Pill: View {
    var text: String
    var foreground: Color
    var background: Color
    var border: Color?
    var chevron = false
    var mono = false

    var body: some View {
        HStack(spacing: 4) {
            Text(text).font(mono ? Typo.monoSm : Typo.labelMd)
            if chevron { Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)) }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(background, in: Capsule())
        .overlay { if let border { Capsule().strokeBorder(border, lineWidth: 1) } }
    }
}

/// Filter chip: selected = filled primary, otherwise outlined white.
struct FilterChip: View {
    var title: String
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(Typo.labelMd)
                .foregroundStyle(selected ? Theme.onPrimary : Theme.onSurface)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(selected ? Theme.primary : Theme.card, in: Capsule())
                .overlay { if !selected { Capsule().strokeBorder(Theme.outline, lineWidth: 1) } }
        }
        .buttonStyle(.plain)
    }
}

/// Wrapping row of views.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, origin) in result.origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (CGSize(width: maxX, height: y + rowHeight), origins)
    }
}

struct SectionTitle: View {
    var title: String
    var trailing: String?
    var body: some View {
        HStack {
            Text(title).font(Typo.headlineMd).foregroundStyle(Theme.onSurface)
            Spacer()
            if let trailing { Text(trailing).font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant) }
        }
    }
}

/// Small label over a value (label-md over body/mono).
struct LabeledValue: View {
    var label: String
    var value: String
    var mono = false
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(Typo.labelMd).foregroundStyle(Theme.onSurfaceVariant)
            Text(value).font(mono ? Typo.monoMd : Typo.bodyLg).foregroundStyle(Theme.onSurface).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Card whose rows are separated by hairlines.
struct RowCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.offset) { index, child in
                    if index > 0 { Rectangle().fill(Theme.outline).frame(height: 1) }
                    child
                }
            }
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radiusCard))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusCard).strokeBorder(Theme.outline, lineWidth: 1))
    }
}

enum RU {
    /// Compact localized duration, e.g. 16ч 30м / 16h 30m / 16h 30min.
    static func duration(_ seconds: Int) -> String {
        let language = UserDefaults.standard.string(forKey: "app.language") ?? "ru"
        let locale = Locale(identifier: ["ru", "en", "es"].contains(language) ? language : "ru")
        return duration(seconds, locale: locale)
    }

    static func duration(_ seconds: Int, locale: Locale) -> String {
        let days = seconds / 86400, hours = seconds % 86400 / 3600, minutes = seconds % 3600 / 60
        if days > 0 { return "\(days)\(L10n.string("unit.day", locale: locale)) \(hours)\(L10n.string("unit.hour", locale: locale))" }
        if hours > 0 { return "\(hours)\(L10n.string("unit.hour", locale: locale)) \(minutes)\(L10n.string("unit.minute", locale: locale))" }
        if minutes > 0 { return "\(minutes)\(L10n.string("unit.minute", locale: locale)) \(seconds % 60)\(L10n.string("unit.second", locale: locale))" }
        return "\(seconds)\(L10n.string("unit.second", locale: locale))"
    }

    static func bytes(_ value: Int64?) -> String {
        guard let value else { return "—" }
        let language = UserDefaults.standard.string(forKey: "app.language") ?? "ru"
        let locale = Locale(identifier: ["ru", "en", "es"].contains(language) ? language : "ru")
        let units = ["unit.byte", "unit.kb", "unit.mb", "unit.gb", "unit.tb"].map { L10n.string($0, locale: locale) }
        var number = Double(value), index = 0
        while number >= 1024, index < units.count - 1 { number /= 1024; index += 1 }
        return index == 0 ? "\(value) \(units[0])" : String(format: "%.1f %@", locale: locale, number, units[index])
    }
}

/// Colours of a routing-policy pill: direct ISP = outlined, proxy = indigo, tunnel = emerald.
struct PolicyStyle {
    let foreground: Color
    let background: Color
    let border: Color?

    init(policy: String?) {
        switch policy {
        case nil, "none": foreground = Theme.onSurface; background = Theme.card; border = Theme.outline
        case "iproxy": foreground = Theme.onTertiaryContainer; background = Theme.tertiaryContainer; border = nil
        default: foreground = Theme.onSecondaryContainer; background = Theme.secondaryContainer; border = nil
        }
    }
}
