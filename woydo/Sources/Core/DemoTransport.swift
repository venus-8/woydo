import Foundation

private final class BundleToken {}

/// Serves the bundled fixtures as if they came from the router. It answers with a complete JSON-RPC
/// envelope so the demo goes through the same decoding path as the network.
actor DemoTransport: UbusTransport {
    private var policiesData: Data?
    private var bindingsData: Data?
    private var tunnelsData: Data?
    private var statsPoll = 0
    nonisolated var certificateSHA256: String? {
        "DE:MO:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:01"
    }

    static func fixture(named name: String, extension ext: String = "json") -> Data? {
        let bundle = Bundle(for: BundleToken.self)
        guard let url = bundle.url(forResource: name, withExtension: ext) else { return nil }
        return try? Data(contentsOf: url)
    }

    func send(_ body: Data) async throws -> Data {
        let request = try JSONDecoder().decode(DemoRequest.self, from: body)
        if request.object == "session", request.method == "login" {
            guard let login = Self.fixture(named: "jsonrpc.session.login.success.SYNTHETIC") else {
                throw UbusError.transport("Fixture missing: login")
            }
            return login
        }
        if request.object == "file", request.method == "read" {
            let path = request.args["path"]?.stringValue
            if path == "/proc/sys/net/netfilter/nf_conntrack_count" { return Self.envelope(id: request.id, payload: Self.fixture(named: "file.read.conntrack-count.SYNTHETIC")!) }
            if path == "/proc/sys/net/netfilter/nf_conntrack_max" { return Self.envelope(id: request.id, payload: Self.fixture(named: "file.read.conntrack-max.SYNTHETIC")!) }
            if path != "/etc/policy-macs" { return Self.envelope(id: request.id, errorCode: -32002, message: "Access denied") }
        }
        if request.object == "iwinfo", request.method == "assoclist",
           request.args["device"]?.stringValue != "phy0.1-ap0" {
            return Self.envelope(id: request.id, payload: Data("{\"results\":[]}".utf8))
        }
        if request.object == "woydo" {
            if policiesData == nil { policiesData = Self.fixture(named: "woydo.policies.SYNTHETIC") }
            if bindingsData == nil { bindingsData = Self.fixture(named: "woydo.bindings.SYNTHETIC") }
            if tunnelsData == nil { tunnelsData = Self.fixture(named: "woydo.tunnels.SYNTHETIC") }
            switch request.method {
            case "policies": return Self.envelope(id: request.id, payload: policiesData!)
            case "bindings": return Self.envelope(id: request.id, payload: bindingsData!)
            case "bind": return try bind(request)
            case "tunnels": return Self.envelope(id: request.id, payload: tunnelsData!)
            case "tunnel_set": return try setTunnel(request)
            case "stats":
                statsPoll += 1
                let sample = statsPoll == 1 ? "woydo.stats.1.SYNTHETIC" : "woydo.stats.2.SYNTHETIC"
                return Self.envelope(id: request.id, payload: Self.fixture(named: sample)!)
            case "conn_top": return Self.envelope(id: request.id, payload: Self.fixture(named: "woydo.conn_top.SYNTHETIC")!)
            case "storage": return Self.envelope(id: request.id, payload: Self.fixture(named: "woydo.storage.SYNTHETIC")!)
            case "tunnel_config": return Self.envelope(id: request.id, payload: Self.fixture(named: "woydo.tunnel_config.SYNTHETIC")!)
            case "circle6": return Self.envelope(id: request.id, payload: Self.fixture(named: "woydo.circle6.SYNTHETIC")!)
            case "wifi_inventory": return Self.envelope(id: request.id, payload: Self.fixture(named: "woydo.wifi_inventory.SYNTHETIC")!)
            default: return Self.envelope(id: request.id, errorCode: -32000, message: "Object not found")
            }
        }
        if request.object == "network.device", request.method == "status" {
            return Self.envelope(id: request.id, payload: Self.fixture(named: "network.device.status.SYNTHETIC")!)
        }
        guard let payload = Self.fixture(named: "\(request.object).\(request.method)") else {
            return Self.envelope(id: request.id, errorCode: -32000, message: "Object not found")
        }
        return Self.envelope(id: request.id, payload: payload)
    }

    private func bind(_ request: DemoRequest) throws -> Data {
        let mac = request.args["mac"]?.stringValue ?? ""
        let policy = request.args["policy"]?.stringValue ?? "none"
        let known = ["nbg1", "ruhel", "nl", "ultra", "iproxy", "none"]
        if !known.contains(policy) { return refusal(request, "unknown_policy", "policy must be one of: \(known.joined(separator: " "))") }
        var object = try JSONSerialization.jsonObject(with: bindingsData!) as! [String: Any]
        var bindings = object["bindings"] as! [[String: Any]]
        let previous = bindings.first { ($0["mac"] as? String) == mac }?["policy"] as? String ?? "none"
        bindings.removeAll { ($0["mac"] as? String) == mac }
        if policy != "none" { bindings.append(["mac": mac, "policy": policy, "name": request.args["name"]?.stringValue ?? "-"]) }
        object["bindings"] = bindings
        bindingsData = try JSONSerialization.data(withJSONObject: object)
        let result: [String: Any] = ["ok": true, "mac": mac, "policy": policy, "previous": previous, "kicked": [], "output": "\(mac) -> \(policy)"]
        return Self.envelope(id: request.id, payload: try JSONSerialization.data(withJSONObject: result))
    }

    private func setTunnel(_ request: DemoRequest) throws -> Data {
        let id = request.args["id"]?.stringValue ?? ""
        let state = request.args["state"]?.stringValue ?? "down"
        var object = try JSONSerialization.jsonObject(with: tunnelsData!) as! [String: Any]
        var tunnels = object["tunnels"] as! [[String: Any]]
        if !tunnels.contains(where: { ($0["id"] as? String) == id }) { return refusal(request, "unknown_tunnel", "id must be one of: nbg1 nl ultra iproxy") }
        for index in tunnels.indices where (tunnels[index]["id"] as? String) == id {
            tunnels[index]["running"] = state == "up"
            tunnels[index]["netifd_up"] = state == "up"
        }
        object["tunnels"] = tunnels
        tunnelsData = try JSONSerialization.data(withJSONObject: object)
        let result: [String: Any] = ["ok": true, "id": id, "state": state, "running": state == "up"]
        return Self.envelope(id: request.id, payload: try JSONSerialization.data(withJSONObject: result))
    }

    private func refusal(_ request: DemoRequest, _ code: String, _ message: String) -> Data {
        let result: [String: Any] = ["ok": false, "error": code, "message": message]
        return Self.envelope(id: request.id, payload: (try? JSONSerialization.data(withJSONObject: result)) ?? Data("{\"ok\":false}".utf8))
    }

    private static func envelope(id: Int, payload: Data) -> Data {
        var data = Data("{\"jsonrpc\":\"2.0\",\"id\":\(id),\"result\":[0,".utf8)
        data.append(payload)
        data.append(Data("]}".utf8))
        return data
    }

    private static func envelope(id: Int, errorCode: Int, message: String) -> Data {
        Data("{\"jsonrpc\":\"2.0\",\"id\":\(id),\"error\":{\"code\":\(errorCode),\"message\":\"\(message)\"}}".utf8)
    }
}

private struct DemoRequest: Decodable {
    let id: Int
    let object: String
    let method: String
    let args: [String: JSONValue]

    private enum Keys: CodingKey { case id, params }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        id = try container.decode(Int.self, forKey: .id)
        var params = try container.nestedUnkeyedContainer(forKey: .params)
        _ = try params.decode(String.self)
        object = try params.decode(String.self)
        method = try params.decode(String.self)
        args = (try? params.decode([String: JSONValue].self)) ?? [:]
    }
}
