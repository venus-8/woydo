import Foundation

enum DeviceType: String, CaseIterable {
    case phone, media, laptop, computer, tablet, network

    var icon: String {
        switch self {
        case .phone: "iphone"
        case .media: "tv"
        case .laptop: "laptopcomputer"
        case .computer: "desktopcomputer"
        case .tablet: "ipad"
        case .network: "wifi.router"
        }
    }

    func title(_ language: String) -> String {
        L10n.string("client.type.\(rawValue)", language: language)
    }

    static func icon(for client: RouterClient, override: DeviceType?) -> String {
        if let override { return override.icon }
        let name = client.name.lowercased()
        let special: [(String, String)] = [
            ("appletv", "appletv"), ("apple-tv", "appletv"),
            ("playstation", "gamecontroller"), ("xbox", "gamecontroller"), ("switch", "gamecontroller"),
            ("nas", "externaldrive"), ("printer", "printer"), ("watch", "applewatch")
        ]
        if let hit = special.first(where: { name.contains($0.0) }) { return hit.1 }
        let type = inferred(client)
        return type == .network && client.isWireless ? "wifi" : type.icon
    }

    static func inferred(_ client: RouterClient) -> DeviceType {
        let name = client.name.lowercased()
        if ["iphone", "phone"].contains(where: name.contains) { return .phone }
        if ["ipad", "tablet"].contains(where: name.contains) { return .tablet }
        if ["macbook", "laptop", "book"].contains(where: name.contains) { return .laptop }
        if ["tv", "playstation", "xbox", "switch"].contains(where: name.contains) { return .media }
        return client.isWireless ? .network : .computer
    }
}

enum DeviceTypeOverrides {
    static let storageKey = "deviceType.overrides"
    static func key(router: String, mac: String) -> String {
        router.lowercased() + "|" + mac.lowercased()
    }
    static func get(_ stored: String, router: String, mac: String) -> DeviceType? {
        guard let data = stored.data(using: .utf8), let values = try? JSONDecoder().decode([String: String].self, from: data),
              let raw = values[key(router: router, mac: mac)] else { return nil }
        return DeviceType(rawValue: raw)
    }
    static func setting(_ type: DeviceType?, in stored: String, router: String, mac: String) -> String {
        var values = (stored.data(using: .utf8).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }) ?? [:]
        values[key(router: router, mac: mac)] = type?.rawValue
        guard let data = try? JSONEncoder().encode(values), let result = String(data: data, encoding: .utf8) else { return stored }
        return result
    }
    static func router(_ address: String, https: Bool) -> String {
        (try? AddressNormalizer.normalize(address, https: https).hostPort) ?? address.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
