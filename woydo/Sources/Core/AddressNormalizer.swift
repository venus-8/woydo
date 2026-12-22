import Foundation

enum AddressError: Error, Equatable, Sendable {
    case empty
    case invalidHost
    case invalidPort
    case unsupportedScheme
}

/// A router address typed by the user, turned into a base URL.
struct NormalizedAddress: Equatable, Sendable {
    let https: Bool
    /// Host as it appears in a URL: IPv6 in brackets, zone id percent-encoded.
    let host: String
    let port: Int?
    let url: URL

    /// `host[:port]` for display.
    var hostPort: String { port.map { "\(host):\($0)" } ?? host }
}

/// Pure function: IPv4, host name, IPv6 (bare or bracketed, optional zone id), optional `:port`,
/// or a pasted URL (its scheme overrides the HTTPS switch; any path is dropped).
enum AddressNormalizer {
    static func normalize(_ raw: String, https defaultHTTPS: Bool) throws -> NormalizedAddress {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AddressError.empty }

        var https = defaultHTTPS
        if let range = text.range(of: "://") {
            switch text[..<range.lowerBound].lowercased() {
            case "https": https = true
            case "http": https = false
            default: throw AddressError.unsupportedScheme
            }
            text = String(text[range.upperBound...])
        }
        if let end = text.firstIndex(where: { "/?#".contains($0) }) {
            text = String(text[..<end])
        }
        if let at = text.lastIndex(of: "@") {
            text = String(text[text.index(after: at)...])
        }
        guard !text.isEmpty else { throw AddressError.invalidHost }

        var host: String
        var portText: String?
        var isIPv6 = false

        if text.hasPrefix("[") {
            guard let close = text.firstIndex(of: "]") else { throw AddressError.invalidHost }
            host = String(text[text.index(after: text.startIndex)..<close])
            let rest = text[text.index(after: close)...]
            if !rest.isEmpty {
                guard rest.hasPrefix(":") else { throw AddressError.invalidHost }
                portText = String(rest.dropFirst())
            }
            isIPv6 = true
        } else {
            let colons = text.filter { $0 == ":" }.count
            if colons > 1 {
                host = text
                isIPv6 = true
            } else if colons == 1, let colon = text.firstIndex(of: ":") {
                host = String(text[..<colon])
                portText = String(text[text.index(after: colon)...])
            } else {
                host = text
            }
        }

        var port: Int?
        if let portText {
            guard let value = Int(portText), (1...65535).contains(value) else { throw AddressError.invalidPort }
            port = value
        }

        if isIPv6 {
            host = try bracketedIPv6(host)
        } else {
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._"))
            guard !host.isEmpty, host.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
                throw AddressError.invalidHost
            }
        }

        let hostPort = port.map { "\(host):\($0)" } ?? host
        guard let url = URL(string: "\(https ? "https" : "http")://\(hostPort)") else {
            throw AddressError.invalidHost
        }
        return NormalizedAddress(https: https, host: host, port: port, url: url)
    }

    private static func bracketedIPv6(_ value: String) throws -> String {
        var address = value
        var zone: String?
        if let percent = value.firstIndex(of: "%") {
            address = String(value[..<percent])
            zone = String(value[value.index(after: percent)...])
        }
        let hex = CharacterSet(charactersIn: "0123456789abcdefABCDEF:.")
        guard address.contains(":"), address.unicodeScalars.allSatisfy({ hex.contains($0) }) else {
            throw AddressError.invalidHost
        }
        guard let zone else { return "[\(address)]" }
        guard !zone.isEmpty else { throw AddressError.invalidHost }
        // A zone that already starts with the encoded percent sign (`25en0` pasted from a URL) is kept.
        if zone.hasPrefix("25"), zone.count > 2 { return "[\(address)%\(zone)]" }
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let encoded = zone.addingPercentEncoding(withAllowedCharacters: safe) else {
            throw AddressError.invalidHost
        }
        return "[\(address)%25\(encoded)]"
    }
}
