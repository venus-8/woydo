import Foundation

/// Stable support codes shown alongside user-facing error messages.
enum AppErrorCode: String, CaseIterable, Sendable {
    case dns = "WY-101"
    case connection = "WY-102"
    case offline = "WY-103"
    case connectionLost = "WY-104"
    case timeout = "WY-105"
    case tls = "WY-106"
    case certificate = "WY-107"
    case transport = "WY-108"
    case disconnected = "WY-109"
    case httpStatus = "WY-201"
    case notUbus = "WY-202"
    case wrongPassword = "WY-203"
    case accessDenied = "WY-204"
    case apiUnavailable = "WY-205"
    case server = "WY-206"
    case refused = "WY-207"
    case decoding = "WY-208"
    case methodNotAllowed = "WY-209"
    case invalidAddress = "WY-301"
    case invalidDeviceName = "WY-302"
    case renameUnavailable = "WY-303"
    case storageUnavailable = "WY-401"
    case backupTooLarge = "WY-402"
    case backupFile = "WY-403"
    case unexpected = "WY-900"

    func display(_ message: String) -> String { "\(message) [\(rawValue)]" }
}

enum RouterStatus: Equatable, Sendable {
    case jsonRPC(Int)
    case ubus(Int)

    var detail: String {
        switch self {
        case .jsonRPC(let code): "JSON-RPC error \(code)"
        case .ubus(let code): "ubus status \(code)"
        }
    }
}

/// Router and transport diagnostics contain source codes and fixed context, never payloads.
enum UbusError: Error, Equatable, Sendable {
    case wrongPassword
    case network(URLError.Code, underlying: String? = nil)
    case transport(String)
    case disconnected
    case certificateTrust(fingerprint: String, detail: String)
    case httpStatus(Int)
    case notUbusEndpoint(String)
    case accessDenied(RouterStatus)
    case routerAPIUnavailable(RouterStatus)
    case server(RouterStatus)
    case writeRefused(String?)
    case decoding(String)
    case methodNotAllowed(String)

    var code: AppErrorCode { presentation.0 }
    var messageKey: String { presentation.1 }

    private var presentation: (AppErrorCode, String) {
        switch self {
        case .network(let code, _):
            switch code {
            case .cannotFindHost, .dnsLookupFailed: (.dns, "error.dns")
            case .cannotConnectToHost: (.connection, "error.connection")
            case .notConnectedToInternet: (.offline, "error.offline")
            case .networkConnectionLost: (.connectionLost, "error.connection_lost")
            case .timedOut: (.timeout, "error.timeout")
            case .serverCertificateHasBadDate, .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
                (.certificate, "error.certificate_trust")
            case .secureConnectionFailed, .clientCertificateRejected, .clientCertificateRequired:
                (.tls, "error.tls")
            default: (.transport, "error.transport")
            }
        case .transport: (.transport, "error.transport")
        case .disconnected: (.disconnected, "error.disconnected")
        case .certificateTrust: (.certificate, "error.certificate_trust")
        case .httpStatus: (.httpStatus, "error.http_status")
        case .wrongPassword: (.wrongPassword, "error.wrong_password")
        case .notUbusEndpoint: (.notUbus, "error.not_ubus")
        case .accessDenied: (.accessDenied, "error.access_denied")
        case .routerAPIUnavailable: (.apiUnavailable, "error.api_unavailable")
        case .server: (.server, "error.server")
        case .writeRefused: (.refused, "error.refused")
        case .decoding: (.decoding, "error.decoding")
        case .methodNotAllowed: (.methodNotAllowed, "error.method_not_allowed")
        }
    }

    var raw: String {
        switch self {
        case .wrongPassword: "session.login: \(RouterStatus.ubus(6).detail)"
        case .network(let code, let underlying):
            ["NSURLErrorDomain \(code.rawValue)", underlying].compactMap { $0 }.joined(separator: " · ")
        case .certificateTrust(let fingerprint, let detail): "\(detail) · SHA-256 \(fingerprint)"
        case .httpStatus(let code): "HTTP status \(code)"
        case .disconnected: "No router connection"
        case .transport(let detail), .notUbusEndpoint(let detail), .decoding(let detail), .methodNotAllowed(let detail):
            detail
        case .accessDenied(let status), .routerAPIUnavailable(let status), .server(let status):
            status.detail
        case .writeRefused(let reason):
            "Router plugin rejected the request" + (reason.map { " (\($0))" } ?? "")
        }
    }

    static func pluginRefusal(_ reason: String?) -> UbusError {
        let knownReasons = ["bad_mac", "unknown_policy", "unknown_tunnel", "busy", "failed"]
        return .writeRefused(reason.flatMap { knownReasons.contains($0) ? $0 : nil })
    }
}

/// Keep native numeric diagnostics without printing arbitrary error descriptions or user info.
enum ErrorDiagnostic {
    static func detail(_ error: Error) -> String {
        let error = error as NSError
        switch error.domain {
        case NSURLErrorDomain, NSPOSIXErrorDomain, NSOSStatusErrorDomain, NSCocoaErrorDomain, NSMachErrorDomain:
            return "\(error.domain) \(error.code)"
        default:
            return "Error code \(error.code)"
        }
    }

    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let native = error as NSError
        return (Task.isCancelled && native.domain == NSURLErrorDomain && native.code == URLError.cancelled.rawValue)
            || (native.domain == NSCocoaErrorDomain && native.code == NSUserCancelledError)
    }
}
