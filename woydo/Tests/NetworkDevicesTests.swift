import Foundation
import Testing
@testable import woydo

@Suite struct NetworkDevicesTests {
    @Test func decodesBridgeAndPortFactsFromNetworkDevicesFixture() throws {
        let data = try #require(DemoTransport.fixture(named: "luci-rpc.getNetworkDevices"))
        let devices = try JSONDecoder().decode(NetworkDevices.self, from: data)

        let bridge = try #require(devices["br-home"])
        #expect(bridge.bridge == true)
        #expect(bridge.ports == ["lan4", "lan2", "lan5", "lan3", "lan1"])
        #expect(bridge.ipaddrs?.first?.address == "192.0.2.1")
        #expect(bridge.stats?.rx_bytes == 108_235_552)

        let port = try #require(devices["lan4"])
        #expect(port.master == "br-home")
        #expect(port.devtype == "dsa")
        #expect(port.link?.carrier == false)
        #expect(port.link?.speed == -1)
    }
}
