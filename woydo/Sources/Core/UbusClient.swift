import Foundation

private struct RPCRequest: Encodable {
    let id: Int
    let session: String
    let object: String
    let method: String
    let args: [String: JSONValue]

    private enum Keys: CodingKey { case jsonrpc, id, method, params }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Keys.self)
        try container.encode("2.0", forKey: .jsonrpc)
        try container.encode(id, forKey: .id)
        try container.encode("call", forKey: .method)
        var params = container.nestedUnkeyedContainer(forKey: .params)
        try params.encode(session)
        try params.encode(object)
        try params.encode(method)
        try params.encode(args)
    }
}

private struct RPCErrorBody: Decodable {
    let code: Int
}

/// `{"result":[status, payload]}` or `{"error":{...}}`. The payload is decoded only into `T`.
private struct RPCResponse<T: Decodable>: Decodable {
    let error: RPCErrorBody?
    let status: Int?
    let payload: T?

    private enum Keys: CodingKey { case jsonrpc, error, result }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        // `jsonrpc` is required: it is what tells an ubus endpoint from any other JSON.
        _ = try container.decode(String.self, forKey: .jsonrpc)
        error = try container.decodeIfPresent(RPCErrorBody.self, forKey: .error)
        if container.contains(.result) {
            var result = try container.nestedUnkeyedContainer(forKey: .result)
            let resultStatus = try result.decode(Int.self)
            status = resultStatus
            payload = resultStatus == 0 && !result.isAtEnd ? try result.decode(T.self) : nil
        } else {
            status = nil
            payload = nil
        }
    }
}

private struct LoginResult: Decodable {
    let ubus_rpc_session: String
}

/// Ubus JSON-RPC client. Only the calls in `allowedCalls` exist; anything else is refused
/// before it reaches the transport.
actor UbusClient {
    /// The whole surface the app uses, including the dedicated woydo control API.
    static let allowedCalls: Set<String> = [
        "session.login",
        "system.board",
        "system.info",
        "network.interface.dump",
        "luci-rpc.getHostHints",
        "luci-rpc.getDHCPLeases",
        "luci-rpc.getWirelessDevices",
        "luci-rpc.getNetworkDevices",
        "iwinfo.assoclist",
        "iwinfo.info",
        "file.read",
        "woydo.policies", "woydo.bindings", "woydo.bind", "woydo.tunnels", "woydo.tunnel_set",
        "woydo.stats", "woydo.conn_top", "woydo.storage", "woydo.tunnel_config", "woydo.circle6",
        "woydo.backup", "woydo.wifi_inventory",
        "luci.getMountPoints", "network.device.status",
    ]
    static let readablePolicyPath = "/etc/policy-macs"
    private static let anonymousSession = String(repeating: "0", count: 32)

    private let transport: any UbusTransport
    private let username: String
    private let password: String
    private var sessionID: String?
    private var nextID = 1

    init(transport: any UbusTransport, username: String, password: String) {
        self.transport = transport
        self.username = username
        self.password = password
    }

    nonisolated var certificateSHA256: String? { transport.certificateSHA256 }

    func login() async throws {
        let args: [String: JSONValue] = [
            "username": .string(username),
            "password": .string(password),
            "timeout": .int(3600),
        ]
        let response: LoginResult = try await send(
            session: Self.anonymousSession, object: "session", method: "login", args: args
        )
        sessionID = response.ubus_rpc_session
    }

    /// Calls a read method. A session that expired (-32002) is re-opened once and the call retried once;
    /// `recoverExpiredSession: false` is for calls where -32002 only means "not permitted".
    func call<T: Decodable & Sendable>(
        _ object: String,
        _ method: String,
        args: [String: JSONValue] = [:],
        recoverExpiredSession: Bool = true,
        as type: T.Type = T.self
    ) async throws -> T {
        let name = "\(object).\(method)"
        guard Self.allowedCalls.contains(name), name != "session.login" else {
            throw UbusError.methodNotAllowed(name)
        }
        if object == "file", ![Self.readablePolicyPath, "/proc/sys/net/netfilter/nf_conntrack_count", "/proc/sys/net/netfilter/nf_conntrack_max"].contains(args["path"]?.stringValue ?? "") {
            throw UbusError.methodNotAllowed("file.read outside \(Self.readablePolicyPath)")
        }
        if sessionID == nil { try await login() }
        do {
            return try await send(session: sessionID ?? Self.anonymousSession, object: object, method: method, args: args)
        } catch UbusError.accessDenied(_) where recoverExpiredSession {
            try await login()
            return try await send(session: sessionID ?? Self.anonymousSession, object: object, method: method, args: args)
        }
    }

    private func send<T: Decodable>(
        session: String, object: String, method: String, args: [String: JSONValue]
    ) async throws -> T {
        let request = RPCRequest(id: nextID, session: session, object: object, method: method, args: args)
        nextID += 1
        let body = try JSONEncoder().encode(request)
        let data = try await transport.send(body)
        if object == "woydo", method == "backup", data.count > 1_500_000 {
            throw UbusError.decoding("backup: reply exceeds the 1.5 MB response limit")
        }

        let response: RPCResponse<T>
        do {
            response = try JSONDecoder().decode(RPCResponse<T>.self, from: data)
        } catch {
            // The envelope is checked first on a throwaway type, so "not JSON-RPC" and "payload does
            // not fit the model" are told apart. Neither message carries any part of the body.
            if (try? JSONDecoder().decode(RPCResponse<JSONValueIgnored>.self, from: data)) == nil {
                throw UbusError.notUbusEndpoint("The reply is not a JSON-RPC envelope")
            }
            throw UbusError.decoding("\(object).\(method): \(Self.describe(error))")
        }
        if let error = response.error {
            let source = RouterStatus.jsonRPC(error.code)
            if error.code == -32002 {
                throw object == "woydo" ? UbusError.routerAPIUnavailable(source) : UbusError.accessDenied(source)
            }
            if error.code == -32000, object == "woydo" { throw UbusError.routerAPIUnavailable(source) }
            throw UbusError.server(source)
        }
        guard let status = response.status else {
            throw UbusError.notUbusEndpoint("JSON-RPC reply without result")
        }
        let source = RouterStatus.ubus(status)
        if status == 6, object == "session", method == "login" { throw UbusError.wrongPassword }
        if status == 6 { throw object == "woydo" ? UbusError.routerAPIUnavailable(source) : UbusError.accessDenied(source) }
        // 3 = method not found, 4 = object not found (ubus status codes).
        if (status == 3 || status == 4), object == "woydo" { throw UbusError.routerAPIUnavailable(source) }
        guard status == 0 else { throw UbusError.server(source) }
        guard let payload = response.payload else {
            throw UbusError.decoding("\(object).\(method): empty result")
        }
        return payload
    }

    private static func describe(_ error: Error) -> String {
        guard let decoding = error as? DecodingError else { return "decoding failed" }
        switch decoding {
        case .keyNotFound: return "missing required field"
        case .typeMismatch, .valueNotFound, .dataCorrupted: return "unexpected response shape"
        @unknown default: return "decoding failed"
        }
    }
}

/// Accepts any payload: used only to confirm an envelope is well formed.
private struct JSONValueIgnored: Decodable {
    init(from decoder: Decoder) throws {}
}
