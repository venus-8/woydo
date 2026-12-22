import Foundation
import Testing

@testable import woydo

@Suite struct BackupTransportTests {
    @Test func backupUsesTheDedicatedRPCMethod() async throws {
        let transport = BackupMockTransport(responseSize: 0)
        let client = UbusClient(transport: transport, username: "root", password: "unused")
        let archive = try await RouterRepository(client: client).backup()
        #expect(archive == Data("abc".utf8))
        #expect(await transport.sawBackupCall)
    }

    @Test func backupReplyIsCappedBeforeJSONDecoding() async throws {
        let transport = BackupMockTransport(responseSize: 1_500_001)
        let client = UbusClient(transport: transport, username: "root", password: "unused")
        await #expect(throws: UbusError.self) {
            try await RouterRepository(client: client).backup()
        }
        #expect(await transport.sawBackupCall)
    }
}

private actor BackupMockTransport: UbusTransport {
    nonisolated var certificateSHA256: String? { nil }
    private let responseSize: Int
    private(set) var sawBackupCall = false

    init(responseSize: Int) { self.responseSize = responseSize }

    func send(_ body: Data) async throws -> Data {
        let request = try JSONSerialization.jsonObject(with: body) as! [String: Any]
        let id = request["id"] as! Int
        let params = request["params"] as! [Any]
        let method = params[2] as! String
        if method == "login" {
            return envelope(id: id, payload: ["ubus_rpc_session": "test-session"])
        }
        sawBackupCall = method == "backup" && (params[1] as? String) == "woydo"
        if responseSize > 0 { return Data(repeating: 0x20, count: responseSize) }
        return envelope(id: id, payload: ["ok": true, "size": 3, "archive_base64": "YWJj"])
    }

    private func envelope(id: Int, payload: [String: Any]) -> Data {
        let object: [String: Any] = ["jsonrpc": "2.0", "id": id, "result": [0, payload]]
        return try! JSONSerialization.data(withJSONObject: object)
    }
}
