import Foundation
import Testing
@testable import woydo

struct MonitorPollFailureTests {
    @MainActor
    @Test func failedMonitorPollClearsCurrentRatesAndKeepsHistory() async {
        let transport = FailThirdMonitorPollTransport()
        let repository = RouterRepository(client: UbusClient(transport: transport, username: "root", password: "synthetic"))
        let model = AppModel(repository: repository)

        await model.pollMonitor()
        await model.pollMonitor()
        #expect(!model.monitorCurrentTrafficByInterface.isEmpty)
        let historyBeforeFailure = model.monitorTrafficByInterface

        await model.pollMonitor()

        #expect(model.monitorError != nil)
        #expect(model.monitorCurrentTrafficByInterface.isEmpty)
        #expect(model.monitorTrafficByInterface == historyBeforeFailure)

        await model.pollMonitor()
        #expect(model.monitorCurrentTrafficByInterface.isEmpty)
        await model.pollMonitor()
        #expect(!model.monitorCurrentTrafficByInterface.isEmpty)
        #expect(model.monitorTrafficByInterface.values.allSatisfy { $0.count == 2 })
    }
}

private actor FailThirdMonitorPollTransport: UbusTransport {
    private let demo = DemoTransport()
    private var systemInfoCalls = 0
    nonisolated var certificateSHA256: String? { nil }

    func send(_ body: Data) async throws -> Data {
        if let request = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
           let params = request["params"] as? [Any], params.count > 2,
           params[1] as? String == "system", params[2] as? String == "info" {
            systemInfoCalls += 1
            if systemInfoCalls == 3 { throw UbusError.transport("Synthetic monitor poll failure") }
        }
        return try await demo.send(body)
    }
}
