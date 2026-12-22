import Foundation

/// Editable host and port fields used by the login form.
struct LoginAddressDraft: Equatable, Sendable {
    var host: String
    var port: String
    var https: Bool

    init(address: String = "", https defaultHTTPS: Bool = true) {
        self.https = defaultHTTPS
        self.port = Self.defaultPort(for: defaultHTTPS)
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            self.host = ""
            return
        }
        guard let normalized = try? AddressNormalizer.normalize(trimmed, https: defaultHTTPS) else {
            self.host = trimmed
            return
        }
        self.host = normalized.host
        self.https = normalized.https
        self.port = normalized.port.map { String($0) } ?? Self.defaultPort(for: normalized.https)
    }

    mutating func updateHost(_ rawValue: String) {
        guard rawValue.contains("://") || (try? AddressNormalizer.normalize(rawValue, https: https).port) != nil,
              let normalized = try? AddressNormalizer.normalize(rawValue, https: https) else { return }
        host = normalized.host
        https = normalized.https
        port = normalized.port.map { String($0) } ?? Self.defaultPort(for: normalized.https)
    }

    mutating func selectProtocol(_ useHTTPS: Bool) {
        let previousDefault = Self.defaultPort(for: https)
        if port.isEmpty || port == previousDefault {
            port = Self.defaultPort(for: useHTTPS)
        }
        https = useHTTPS
    }

    /// Returns the canonical address accepted by `AddressNormalizer`, omitting the scheme's default port.
    var composedAddress: String {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPort = port.trimmingCharacters(in: .whitespacesAndNewlines)
        let canonicalHost = (try? AddressNormalizer.normalize(trimmedHost, https: https).host) ?? trimmedHost
        let defaultPort = Self.defaultPort(for: https)
        guard !canonicalHost.isEmpty, !trimmedPort.isEmpty, trimmedPort != defaultPort else { return canonicalHost }
        return "\(canonicalHost):\(trimmedPort)"
    }

    private static func defaultPort(for https: Bool) -> String { https ? "443" : "80" }
}
