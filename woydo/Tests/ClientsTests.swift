import Foundation
import Testing

@testable import woydo

@Suite struct ClientsTests {
    private func load() async throws -> (UbusClient, ClientsResult) {
        let client = UbusClient(transport: DemoTransport(), username: "root", password: "x")
        let result = try await RouterRepository(client: client).clients()
        return (client, result)
    }

    @Test func everyFixtureClientAppearsOnce() async throws {
        let (_, result) = try await load()
        let macs = result.clients.map(\.mac)
        #expect(macs.sorted() == (1...7).map { "02:00:00:00:00:0\($0)" })
        #expect(Set(macs).count == macs.count)
    }

    @Test func networksAndConnections() async throws {
        let (_, result) = try await load()
        let byName = Dictionary(uniqueKeysWithValues: result.clients.map { ($0.name, $0) })
        #expect(byName["desktop-2"]?.network == "home")
        #expect(byName["desktop-2"]?.ssid == nil)
        #expect(byName["desktop-2"]?.connectionLabel == "wired")
        for name in ["desktop-1", "laptop-1", "tablet-1", "phone-1", "tv-1"] {
            #expect(byName[name]?.network == "v6only", "\(name)")
            #expect(byName[name]?.ssid == "wifi-a", "\(name)")
        }
        #expect(byName["phone-2"]?.network == nil)
    }

    @Test func policiesFromTheFixtureFile() async throws {
        let (_, result) = try await load()
        #expect(result.policyAvailable)
        let byName = Dictionary(uniqueKeysWithValues: result.clients.map { ($0.name, $0.policy) })
        #expect(byName["desktop-1"] == "exit-a")
        #expect(byName["laptop-1"] == "exit-b")
        #expect(byName["desktop-2"] == .some(nil))
    }

    @Test func routerAndGatewayAreNotClients() async throws {
        let (_, result) = try await load()
        let macs = Set(result.clients.map(\.mac))
        for router in ["02:00:00:00:00:10", "02:00:00:00:00:11", "02:00:00:00:00:13", "02:00:00:00:00:20"] {
            #expect(!macs.contains(router))
        }
    }

    @Test func overview() async throws {
        let client = UbusClient(transport: DemoTransport(), username: "root", password: "x")
        let overview = try await RouterRepository(client: client).overview()
        #expect(overview.board.model == "Netcraze router")
        #expect(overview.board.release?.version == "25.12.6")
        #expect(overview.wanIPv4 == ["198.51.100.2"])
        #expect(overview.wanIPv6 == ["2001:db8:0:2::1000"])
    }
}

@Suite struct ClientPolicyTests {
    @Test func wirelessNetworksIncludeAccessPointsWithNoClients() {
        let inputs = ClientInputs(
            hints: [:],
            leases: DHCPLeases(dhcp_leases: nil),
            wireless: ["radio0": WirelessRadio(interfaces: [
                .init(section: nil, ifname: "wlan0", config: .init(ssid: "empty-ap", network: ["lan"], disabled: false, mode: "ap", channel: "44", encryption: "sae"), iwinfo: .init(channel: 44)),
                .init(section: nil, ifname: "wlan1", config: .init(ssid: "disabled-ap", network: ["lan"], disabled: true, mode: "ap", channel: "36", encryption: "sae-mixed"), iwinfo: nil),
                .init(section: nil, ifname: "wlan2", config: .init(ssid: "", network: ["lan"], disabled: false, mode: nil, channel: nil, encryption: nil), iwinfo: nil),
            ])],
            netDevices: [:],
            dump: InterfaceDump(interface: []),
            assoc: [:],
            policyText: nil
        )

        let result = ClientBuilder.build(inputs)

        #expect(result.clients.isEmpty)
        #expect(result.wirelessAccessPoints == [
            WirelessAccessPoint(id: "wlan0", ssid: "empty-ap", enabled: true, mode: "ap", channel: "44", encryption: "sae"),
            WirelessAccessPoint(id: "wlan1", ssid: "disabled-ap", enabled: false, mode: "ap", channel: "36", encryption: "sae-mixed"),
        ])
    }

    @Test func sameSSIDOnSeparateInterfacesRemainsSeparate() {
        let inputs = ClientInputs(
            hints: [:], leases: DHCPLeases(dhcp_leases: nil),
            wireless: ["radio0": WirelessRadio(interfaces: [
                .init(section: nil, ifname: "wlan0", config: .init(ssid: "home", network: ["lan"], disabled: false, mode: "ap", channel: "6", encryption: "psk2"), iwinfo: nil),
                .init(section: nil, ifname: "wlan1", config: .init(ssid: "home", network: ["lan"], disabled: false, mode: "ap", channel: "44", encryption: "sae"), iwinfo: nil),
            ])], netDevices: [:], dump: InterfaceDump(interface: []), assoc: [:], policyText: nil
        )
        let result = ClientBuilder.build(inputs)
        #expect(result.wirelessAccessPoints.map(\.id) == ["wlan0", "wlan1"])
    }

    @Test func missingPolicyFileHidesPolicies() {
        var inputs = ClientInputs(
            hints: ["02:00:00:00:00:01": HostHint(name: "a", ipaddrs: [], ip6addrs: [])],
            leases: DHCPLeases(dhcp_leases: nil), wireless: [:], netDevices: [:],
            dump: InterfaceDump(interface: []), assoc: [:], policyText: nil
        )
        let result = ClientBuilder.build(inputs)
        #expect(!result.policyAvailable)
        #expect(result.clients.first?.policy == nil)
        inputs.policyText = "02:00:00:00:00:01 nl x\n"
        #expect(ClientBuilder.build(inputs).clients.first?.policy == "nl")
    }
}

@Suite struct UbusClientTests {
    /// Answers every call with -32002, counting logins and calls.
    actor Counter { var logins = 0; var calls = 0
        func login() { logins += 1 }
        func call() { calls += 1 } }
    struct DeniedTransport: UbusTransport {
        let counter: Counter
        var certificateSHA256: String? { nil }
        func send(_ body: Data) async throws -> Data {
            let text = String(decoding: body, as: UTF8.self)
            if text.contains("\"login\"") {
                await counter.login()
                return Data(#"{"jsonrpc":"2.0","id":1,"result":[0,{"ubus_rpc_session":"abc"}]}"#.utf8)
            }
            await counter.call()
            return Data(#"{"jsonrpc":"2.0","id":1,"error":{"code":-32002,"message":"Access denied"}}"#.utf8)
        }
    }
    struct WrongPasswordTransport: UbusTransport {
        var certificateSHA256: String? { nil }
        func send(_ body: Data) async throws -> Data { Data(#"{"jsonrpc":"2.0","id":1,"result":[6]}"#.utf8) }
    }
    struct HTMLTransport: UbusTransport {
        var certificateSHA256: String? { nil }
        func send(_ body: Data) async throws -> Data { Data("<html>hello</html>".utf8) }
    }

    @Test func writeMethodsAreRefused() async throws {
        let client = UbusClient(transport: DemoTransport(), username: "root", password: "x")
        for (object, method) in [("uci", "get"), ("uci", "set"), ("uci", "commit"), ("file", "exec"), ("system", "reboot"), ("network", "reload")] {
            await #expect(throws: UbusError.methodNotAllowed("\(object).\(method)")) {
                let _: BoardInfo = try await client.call(object, method)
            }
        }
        #expect(UbusClient.allowedCalls.allSatisfy { name in
            !["set", "add", "delete", "apply", "reload", "restart", "exec", "write", "remove"].contains { name.hasSuffix(".\($0)") }
        })
    }

    @Test func expiredSessionIsReopenedOnceAndRetriedOnce() async throws {
        let counter = Counter()
        let client = UbusClient(transport: DeniedTransport(counter: counter), username: "root", password: "x")
        await #expect(throws: UbusError.accessDenied(.jsonRPC(-32002))) {
            let _: BoardInfo = try await client.call("system", "board")
        }
        #expect(await counter.logins == 2)
        #expect(await counter.calls == 2)
    }

    @Test func deniedWithoutRecoveryDoesNotLoopLogin() async throws {
        let counter = Counter()
        let client = UbusClient(transport: DeniedTransport(counter: counter), username: "root", password: "x")
        await #expect(throws: UbusError.accessDenied(.jsonRPC(-32002))) {
            let _: FileRead = try await client.call(
                "file", "read", args: ["path": .string("/etc/policy-macs")], recoverExpiredSession: false
            )
        }
        #expect(await counter.logins == 1)
        #expect(await counter.calls == 1)
    }

    @Test func wrongPassword() async throws {
        let client = UbusClient(transport: WrongPasswordTransport(), username: "root", password: "x")
        await #expect(throws: UbusError.wrongPassword) { try await client.login() }
    }

    @Test func nonUbusEndpoint() async throws {
        let client = UbusClient(transport: HTMLTransport(), username: "root", password: "x")
        await #expect(throws: UbusError.self) { try await client.login() }
        do { try await client.login() } catch let error as UbusError {
            guard case .notUbusEndpoint = error else { Issue.record("got \(error)"); return }
        }
    }

    @Test func demoLoginDecodesLeniently() async throws {
        let client = UbusClient(transport: DemoTransport(), username: "root", password: "x")
        try await client.login()
    }
}
