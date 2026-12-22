import Foundation
import Testing

@testable import woydo

@Suite struct FixtureDecodingTests {
    private func fixture(_ name: String) throws -> Data {
        try #require(DemoTransport.fixture(named: name), "fixture \(name) is missing from the bundle")
    }

    private func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        try JSONDecoder().decode(type, from: fixture(name))
    }

    @Test func systemBoard() throws {
        let board = try decode(BoardInfo.self, "system.board")
        #expect(board.model == "Netcraze router")
        #expect(board.release?.version == "25.12.6")
    }

    @Test func wirelessInventoryMergesBySectionRatherThanSSID() throws {
        let payload = Data(#"{"ok":true,"interfaces":[{"id":"cfg000","ssid":"same","enabled":true,"mode":"ap","channel":"44","encryption":"sae","radio":"radio1"},{"id":"cfg001","ssid":"same","enabled":false,"mode":"ap","channel":"44","encryption":"sae","radio":"radio1"}]}"#.utf8)
        let reply = try JSONDecoder().decode(WirelessConfigReply.self, from: payload)
        let active = WirelessAccessPoint(id: "phy1-ap0", ssid: "same", enabled: true,
                                         mode: "ap", channel: "36", encryption: "sae")
        let inventory = RouterRepository.mergeWirelessInventory(active: [active], configured: reply, activeSections: ["cfg000"])
        #expect(inventory.map(\.ssid) == ["same", "same"])
        #expect(inventory.last?.enabled == false && inventory.last?.id == "cfg001")
        #expect(RouterRepository.mergeWirelessInventory(active: [active], configured: nil) == [active])
    }

    @Test func systemInfo() throws {
        let info = try decode(SystemInfo.self, "system.info")
        #expect(info.uptime == 4718)
        #expect(info.load?.count == 3)
        #expect(info.memory?.total == 1_027_956_736)
    }

    @Test func backupReplyPreservesArchiveBytes() throws {
        let reply = BackupArchiveReply(ok: true, size: 3, archiveBase64: "YWJj", error: nil, message: nil)
        #expect(try RouterRepository.decodeBackup(reply) == Data("abc".utf8))
        let wrapped = BackupArchiveReply(ok: true, size: 3, archiveBase64: "YW\nJj", error: nil, message: nil)
        #expect(try RouterRepository.decodeBackup(wrapped) == Data("abc".utf8))
    }

    @Test func backupReplyRejectsSizeMismatchAndOversize() throws {
        let mismatch = BackupArchiveReply(ok: true, size: 4, archiveBase64: "YWJj", error: nil, message: nil)
        #expect(throws: UbusError.self) { try RouterRepository.decodeBackup(mismatch) }

        let oversized = BackupArchiveReply(ok: true, size: 1_048_577, archiveBase64: "YWJj", error: nil, message: nil)
        #expect(throws: UbusError.self) { try RouterRepository.decodeBackup(oversized) }

        let malformed = BackupArchiveReply(ok: true, size: 3, archiveBase64: "Y!WJj", error: nil, message: nil)
        #expect(throws: UbusError.self) { try RouterRepository.decodeBackup(malformed) }

        let rejected = BackupArchiveReply(ok: false, size: nil, archiveBase64: nil, error: "too_large", message: "too large")
        #expect(throws: BackupExportError.self) { try RouterRepository.decodeBackup(rejected) }
    }

    @Test func statsFixtures() throws {
        let first = try decode(MonitorStats.self, "woydo.stats.1.SYNTHETIC")
        #expect(first.cores == 4)
        #expect(first.cpu?.idle == 900_000)
        #expect(first.conntrack?.count == 332 && first.conntrack?.max == 62_976)
        #expect(first.temps?.first?.zone == "cpu-thermal" && first.temps?.first?.celsius == 52.3)
    }

    @Test func cpuPercentFromTwoSamples() throws {
        let first = try #require(try decode(MonitorStats.self, "woydo.stats.1.SYNTHETIC").cpu)
        let second = try #require(try decode(MonitorStats.self, "woydo.stats.2.SYNTHETIC").cpu)
        // d_total 1010, d_idle+iowait 850: busy 160 / 1010
        #expect(abs(AppModel.cpuPercent(first, second) - 15.8416) < 0.01)
        #expect(AppModel.cpuPercent(first, first) == 0)
        #expect(AppModel.cpuPercent(second, first) == 0)
    }

    @Test func connTopFixture() throws {
        let top = try decode(ConnTopReply.self, "woydo.conn_top.SYNTHETIC")
        #expect(top.total == 332 && top.unreplied == 4 && top.truncated == false)
        #expect(top.byProto?["tcp"] == 210)
        #expect(top.tcpStates?["ESTABLISHED"] == 150)
        #expect(top.topSrc?.first == ConnTopReply.Source(src: "192.0.2.10", count: 88))
    }

    @Test func storageFixture() throws {
        let mount = try #require(try decode(StorageReply.self, "woydo.storage.SYNTHETIC").mounts?.first)
        #expect(mount.mount == "/mnt/torrents" && mount.usb == true && mount.ro == false && mount.fstype == "ext4")
        #expect(mount.model == "Disk 3.0" && mount.total == 125_000_000_000 && mount.used == 52_500_000_000 && mount.avail == 72_500_000_000)
    }

    @Test func tunnelConfigFixture() throws {
        let tunnel = try #require(try decode(TunnelConfigReply.self, "woydo.tunnel_config.SYNTHETIC").tunnels?.first)
        #expect(tunnel.id == "nl" && tunnel.mtu == 1420 && tunnel.listenPort == 51820 && tunnel.obfuscation == true)
        #expect(tunnel.addresses == ["10.9.4.6/32", "fd00:4:9:9::6/128"])
        let peer = try #require(tunnel.peers?.first)
        #expect(peer.peerID == "a1b2c3d4" && peer.keepalive == 60 && peer.lastHandshakeAge == 13 && peer.allowedIPs == ["0.0.0.0/0", "::/0"])
    }

    @Test func circle6Fixture() throws {
        let reply = try decode(Circle6Reply.self, "woydo.circle6.SYNTHETIC")
        #expect(reply.dns64?.running == true && reply.dns64?.uptimeS == 86_000 && reply.dns64?.rssKB == 21_000)
        #expect(reply.nat64?.expected == 2 && reply.nat64?.running == 1)
        let down = try #require(reply.nat64?.instances?.last)
        #expect(down.instance == "nat64t107" && down.policy == "nl" && down.running == false && down.uptimeS == nil && down.rxBytes == nil)
    }

    @Test func mountPointsFixture() throws {
        let mount = try #require(try decode(MountPointsReply.self, "luci.getMountPoints.SYNTHETIC").result?.first)
        #expect(mount.device == "/dev/sda1" && mount.mount == "/mnt/torrents" && mount.size == 125_000_000_000 && mount.avail == 72_500_000_000)
    }

    @Test func networkDeviceStatusFixture() throws {
        let devices = try decode([String: DeviceCounters.Entry].self, "network.device.status.SYNTHETIC")
        #expect(devices["eth0"]?.statistics?.rxBytes == 1_200_000 && devices["eth0"]?.statistics?.txBytes == 830_000)
        #expect(devices["awg1"]?.statistics?.rxBytes == 44_000)
    }

    @Test func conntrackFileReadFixtures() throws {
        let count = try decode(FileRead.self, "file.read.conntrack-count.SYNTHETIC")
        let max = try decode(FileRead.self, "file.read.conntrack-max.SYNTHETIC")
        #expect(Int(count.data.trimmingCharacters(in: .whitespacesAndNewlines)) == 332)
        #expect(Int(max.data.trimmingCharacters(in: .whitespacesAndNewlines)) == 62_976)
    }

    @Test func throughputDeltaNeverNegative() {
        #expect(Throughput.rate(previous: 100, current: 250, seconds: 3) == 50)
        #expect(Throughput.rate(previous: 250, current: 10, seconds: 3) == nil)
        #expect(Throughput.rate(previous: 100, current: 200, seconds: 0) == nil)
        #expect(Throughput.rate(previous: 100, current: 200, seconds: 30) == nil)
    }

    @Test func samplerUsesWanOnlyAndSurvivesCounterReset() throws {
        func devices(_ rx: Int64, _ tx: Int64) -> [String: DeviceCounters.Entry] {
            let json = #"{"wan":{"statistics":{"rx_bytes":\#(rx),"tx_bytes":\#(tx)}},"awg1":{"statistics":{"rx_bytes":999999,"tx_bytes":999999}}}"#
            return try! JSONDecoder().decode([String: DeviceCounters.Entry].self, from: Data(json.utf8))
        }
        var sampler = ThroughputSampler()
        let t0 = Date(timeIntervalSince1970: 1000)
        let first = sampler.update(devices: devices(1000, 500), wanDevice: "wan", now: t0)
        #expect(first.rx == 0 && first.tx == 0)
        let second = sampler.update(devices: devices(4000, 1700), wanDevice: "wan", now: t0.addingTimeInterval(3))
        #expect(second.rx == 1000 && second.tx == 400)
        let reset = sampler.update(devices: devices(10, 5), wanDevice: "wan", now: t0.addingTimeInterval(6))
        #expect(reset.rx == 0 && reset.tx == 0)
        let after = sampler.update(devices: devices(310, 35), wanDevice: "wan", now: t0.addingTimeInterval(9))
        #expect(after.rx == 100 && after.tx == 10)
        let stale = sampler.update(devices: devices(9000, 9000), wanDevice: "wan", now: t0.addingTimeInterval(60))
        #expect(stale.rx == 0 && stale.tx == 0)
    }

    @Test func monitorFallsBackToConntrackFilesWithoutPlugin() async throws {
        let client = UbusClient(transport: DemoWithoutWoydoTransport(), username: "demo", password: "demo")
        let (_, stats, devices) = try await RouterRepository(client: client).monitor()
        #expect(stats?.cpu == nil)
        #expect(stats?.conntrack?.count == 332 && stats?.conntrack?.max == 62_976)
        #expect(devices["wan"]?.statistics?.rxBytes == 1_200_000)
    }

    @Test func missingMethodHidesOnlyThatSection() async throws {
        for missing in ["stats", "conn_top", "storage", "tunnel_config", "circle6"] {
            let client = UbusClient(transport: MissingMethodTransport(method: missing), username: "demo", password: "demo")
            let repository = RouterRepository(client: client)
            let (_, stats, _) = try await repository.monitor()
            let (_, enriched) = try await repository.storage()
            #expect((stats?.cpu != nil) == (missing != "stats"), "stats with \(missing) missing")
            #expect(((try? await repository.connTop()) != nil) == (missing != "conn_top"), "conn_top with \(missing) missing")
            #expect((enriched != nil) == (missing != "storage"), "storage with \(missing) missing")
            #expect(((try? await repository.tunnelConfig("nl")) != nil) == (missing != "tunnel_config"), "tunnel_config with \(missing) missing")
            #expect(((try? await repository.circle6()) != nil) == (missing != "circle6"), "circle6 with \(missing) missing")
        }
    }

    @Test func interfaceDump() throws {
        let dump = try decode(InterfaceDump.self, "network.interface.dump")
        let wan = try #require(dump.interface.first { $0.interface == "wan" })
        #expect(wan.ipv4?.first?.address == "198.51.100.2")
        let v6only = try #require(dump.interface.first { $0.interface == "v6only" })
        #expect(v6only.prefixAssignments?.count == 2)
    }

    @Test func hostHintsDHCPAndDevices() throws {
        #expect(try decode(HostHints.self, "luci-rpc.getHostHints").count == 11)
        #expect(try decode(DHCPLeases.self, "luci-rpc.getDHCPLeases").dhcp_leases?.count == 1)
        #expect(try decode(NetworkDevices.self, "luci-rpc.getNetworkDevices")["br-v6"]?.mac == "02:00:00:00:00:13")
    }

    @Test func wirelessDevices() throws {
        let radios = try decode(WirelessDevices.self, "luci-rpc.getWirelessDevices")
        let iface = try #require(radios["radio1"]?.interfaces?.first)
        #expect(iface.ifname == "phy0.1-ap0")
        #expect(iface.config?.ssid == "wifi-a")
        #expect(iface.config?.network == ["v6only"])
    }

    @Test func assocList() throws {
        let list = try decode(AssocList.self, "iwinfo.assoclist")
        #expect(list.results?.count == 5)
        #expect(list.results?.first?.tx?.rate == 960_700)
    }

    @Test func fileRead() throws {
        let file = try decode(FileRead.self, "file.read")
        #expect(file.data.contains("02:00:00:00:00:05 exit-a phone-2"))
    }

    @Test func envelopeFixtures() throws {
        // Reference bodies of the error cases; the login success one is invented, only the session id is needed.
        struct Probe: Decodable { let error: E?; struct E: Decodable { let code: Int } }
        #expect(try decode(Probe.self, "jsonrpc.access-denied").error?.code == -32002)
        #expect(try decode(Probe.self, "jsonrpc.object-not-found").error?.code == -32000)
        #expect(try decode(Probe.self, "jsonrpc.parse-error").error?.code == -32700)
        _ = try fixture("jsonrpc.session.login.wrong-password")
        _ = try fixture("jsonrpc.session.login.success.SYNTHETIC")
    }

    @Test func referenceOnlyFixturesAreValidJSON() throws {
        let names = [
            "dhcp.ipv6leases", "hostapd.phy0.1-ap0.get_clients", "hostapd.phy0.1-ap0.get_status",
            "ip.link.bridge_slave", "ip.neigh", "iwinfo.devices", "iwinfo.info",
            "luci-rpc.getDUIDHints", "network.wireless.status",
        ]
        for name in names {
            _ = try JSONSerialization.jsonObject(with: fixture(name))
        }
    }

    @Test func policyFixtureFile() throws {
        let text = try #require(String(data: fixture(named: "policy-macs", ext: "txt"), encoding: .utf8))
        #expect(ClientBuilder.parsePolicies(text).count == 6)
    }

    @Test func woydoObjectNotFoundIsDistinctUnavailableState() async throws {
        let client = UbusClient(transport: UnavailableWoydoTransport(), username: "demo", password: "demo")
        do {
            let _: PoliciesReply = try await client.call("woydo", "policies", recoverExpiredSession: false)
            Issue.record("Expected the missing router API to be detected")
        } catch let error as UbusError {
            #expect(error == .routerAPIUnavailable(.jsonRPC(-32000)))
        }
    }

    @Test func optionalNewMethodsDegradeIndependently() async throws {
        let client = UbusClient(transport: UnavailableWoydoTransport(), username: "demo", password: "demo")
        try await client.login()
        let repository = RouterRepository(client: client)
        let unavailable = UbusError.routerAPIUnavailable(.jsonRPC(-32000))
        await #expect(throws: unavailable) { try await repository.circle6() }
        await #expect(throws: unavailable) { try await repository.connTop() }
        await #expect(throws: unavailable) { try await repository.tunnelConfig("nl") }
        let (points, enriched) = try await repository.storage()
        #expect(points == nil && enriched == nil)
    }

    @Test @MainActor func demoBindingWriteChangesInMemory() async throws {
        let client = UbusClient(transport: DemoTransport(), username: "demo", password: "demo")
        try await client.login()
        let repository = RouterRepository(client: client)
        let before = try await repository.controlData()
        #expect(before.bindings.first(where: { $0.mac == "02:00:00:00:00:04" })?.policy == "nbg1")
        _ = try await repository.bind(mac: "02:00:00:00:00:04", policy: "nl")
        let after = try await repository.controlData()
        #expect(after.bindings.first(where: { $0.mac == "02:00:00:00:00:04" })?.policy == "nl")
    }

    @Test @MainActor func demoTunnelToggleRunsWithoutConfirmation() async throws {
        let client = UbusClient(transport: DemoTransport(), username: "demo", password: "demo")
        try await client.login()
        let repository = RouterRepository(client: client)
        let before = try await repository.controlData()
        let tunnel = try #require(before.tunnels.first(where: { $0.id == "nl" }))
        #expect(tunnel.isUp)
        _ = try await repository.setTunnel("nl", state: "down")
        let after = try await repository.controlData()
        #expect(after.tunnels.first(where: { $0.id == "nl" })?.isUp == false)
    }

    @Test func policiesFixture() throws {
        let reply = try decode(PoliciesReply.self, "woydo.policies.SYNTHETIC")
        let policies = try #require(reply.policies)
        #expect(policies.map(\.id) == ["nbg1", "ruhel", "nl", "ultra", "iproxy", "none"])
        let none = try #require(policies.last)
        #expect(none.mark == nil && none.table == nil && none.tunnel == nil && none.ipv4 == true)
        #expect(policies[1].note == "domain list via nbg1 tunnel")
    }

    @Test func bindingsFixture() throws {
        let bindings = try #require(try decode(BindingsReply.self, "woydo.bindings.SYNTHETIC").bindings)
        #expect(bindings.map(\.policy) == ["nbg1", "ruhel", "nl"])
        #expect(bindings[0].displayName == "phone-1")
        #expect(PolicyBinding(mac: "02:00:00:00:00:09", policy: "nl", name: "-").displayName == "02:00:00:00:00:09")
    }

    @Test func bindFixture() throws {
        let reply = try decode(BindReply.self, "woydo.bind.SYNTHETIC")
        #expect(reply.ok && reply.dryRun == nil)
        #expect(reply.mac == "02:00:00:00:00:04" && reply.policy == "nl" && reply.previous == "nbg1")
        #expect(reply.kicked == ["phone0.1-ap0"])
        let dry = try JSONDecoder().decode(BindReply.self, from: Data(#"{"ok":true,"dry_run":true,"mac":"02:00:00:00:00:04","policy":"nl","output":"x"}"#.utf8))
        #expect(dry.dryRun == true && dry.previous == nil)
    }

    @Test func tunnelsFixture() throws {
        let reply = try decode(TunnelsReply.self, "woydo.tunnels.SYNTHETIC")
        let tunnels = try #require(reply.tunnels)
        #expect(reply.now == 1_781_700_000)
        #expect(tunnels[0].netifdUp == true && tunnels[0].lastHandshakeAge == 118 && tunnels[0].rxBytes == 123_456_789)
        let iproxy = try #require(tunnels.last)
        #expect(iproxy.kind == "singbox" && iproxy.lastHandshakeAge == nil && iproxy.endpoint == nil)
    }

    @Test func tunnelSetFixture() throws {
        let reply = try decode(TunnelSetReply.self, "woydo.tunnel_set.SYNTHETIC")
        #expect(reply.ok && reply.id == "nl" && reply.state == "down" && reply.running == false)
    }

    @Test func notInstalledCoversObjectNotFoundAccessDeniedAndUbusStatuses() async throws {
        for (body, status) in [
            (#"{"jsonrpc":"2.0","id":1,"error":{"code":-32000,"message":"Object not found"}}"#, RouterStatus.jsonRPC(-32000)),
            (#"{"jsonrpc":"2.0","id":1,"error":{"code":-32002,"message":"Access denied"}}"#, .jsonRPC(-32002)),
            (#"{"jsonrpc":"2.0","id":1,"result":[6,{"message":"different response schema"}]}"#, .ubus(6)),
            (#"{"jsonrpc":"2.0","id":1,"result":[4]}"#, .ubus(4)),
        ] {
            let client = UbusClient(transport: CannedWoydoTransport(body: body), username: "demo", password: "demo")
            do {
                let _: PoliciesReply = try await client.call("woydo", "policies", recoverExpiredSession: false)
                Issue.record("Expected routerAPIUnavailable for \(body)")
            } catch let error as UbusError {
                #expect(error == .routerAPIUnavailable(status))
            }
        }
    }

    @Test @MainActor func notInstalledFallsBackToReadOnlyTunnels() async throws {
        let client = UbusClient(transport: DemoWithoutWoydoTransport(), username: "demo", password: "demo")
        let data = try await RouterRepository(client: client).controlData()
        #expect(!data.apiInstalled && data.policies.isEmpty && data.bindings.isEmpty)
        #expect(data.tunnels.contains { $0.id == "nbg1" })
    }

    @Test @MainActor func demoTunnelWriteChangesInMemory() async throws {
        let client = UbusClient(transport: DemoTransport(), username: "demo", password: "demo")
        let repository = RouterRepository(client: client)
        #expect(try await repository.controlData().tunnels.first { $0.id == "nl" }?.isUp == true)
        let reply = try await repository.setTunnel("nl", state: "down")
        #expect(reply.running == false)
        #expect(try await repository.controlData().tunnels.first { $0.id == "nl" }?.isUp == false)
    }

    @Test @MainActor func demoWriteRefusalIsReportedAndStateUnchanged() async throws {
        let client = UbusClient(transport: DemoTransport(), username: "demo", password: "demo")
        let repository = RouterRepository(client: client)
        do {
            _ = try await repository.bind(mac: "02:00:00:00:00:04", policy: "bogus")
            Issue.record("Expected a refusal")
        } catch let error as UbusError {
            #expect(error == .writeRefused("unknown_policy"))
        }
        do { _ = try await repository.setTunnel("nope", state: "up"); Issue.record("Expected a refusal") } catch is UbusError {}
        #expect(try await repository.controlData().bindings.first { $0.mac == "02:00:00:00:00:04" }?.policy == "nbg1")
    }

    private func fixture(named name: String, ext: String) throws -> Data {
        try #require(DemoTransport.fixture(named: name, extension: ext))
    }
}

private struct UnavailableWoydoTransport: UbusTransport {
    var certificateSHA256: String? { nil }
    func send(_ body: Data) async throws -> Data {
        let request = try JSONDecoder().decode(DemoRequestForTest.self, from: body)
        if request.ubusMethod == "login" { return try #require(DemoTransport.fixture(named: "jsonrpc.session.login.success.SYNTHETIC")) }
        return try #require(DemoTransport.fixture(named: "jsonrpc.object-not-found"))
    }
}

private struct DemoRequestForTest: Decodable {
    let ubusMethod: String
    private enum Keys: CodingKey { case params }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        var params = try container.nestedUnkeyedContainer(forKey: .params)
        _ = try params.decode(String.self)
        _ = try params.decode(String.self)
        ubusMethod = try params.decode(String.self)
    }
}

private struct CannedWoydoTransport: UbusTransport {
    let body: String
    var certificateSHA256: String? { nil }
    func send(_ request: Data) async throws -> Data {
        let probe = try JSONDecoder().decode(DemoRequestForTest.self, from: request)
        if probe.ubusMethod == "login" { return try #require(DemoTransport.fixture(named: "jsonrpc.session.login.success.SYNTHETIC")) }
        return Data(body.utf8)
    }
}

/// Fixtures for everything except the woydo object, which answers "Object not found" like a router without the plugin.
private actor DemoWithoutWoydoTransport: UbusTransport {
    nonisolated var certificateSHA256: String? { nil }
    private let demo = DemoTransport()
    func send(_ body: Data) async throws -> Data {
        let text = String(decoding: body, as: UTF8.self)
        if text.contains("\"woydo\"") { return try #require(DemoTransport.fixture(named: "jsonrpc.object-not-found")) }
        return try await demo.send(body)
    }
}

/// Demo fixtures, except one woydo method that answers "Object not found" like an older plugin.
private actor MissingMethodTransport: UbusTransport {
    nonisolated var certificateSHA256: String? { nil }
    private let demo = DemoTransport()
    let method: String
    init(method: String) { self.method = method }
    func send(_ body: Data) async throws -> Data {
        let text = String(decoding: body, as: UTF8.self)
        if text.contains("\"woydo\""), text.contains("\"\(method)\"") { return try #require(DemoTransport.fixture(named: "jsonrpc.object-not-found")) }
        return try await demo.send(body)
    }
}
