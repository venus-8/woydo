import Testing
@testable import woydo

@Suite struct DeviceTypeTests {
    @Test func overridesAreIsolatedAndCanBeReset() {
        let first = DeviceTypeOverrides.setting(.tablet, in: "", router: "router-a:443", mac: "AA:BB:CC:DD:EE:FF")
        let second = DeviceTypeOverrides.setting(.phone, in: first, router: "router-b:443", mac: "aa:bb:cc:dd:ee:ff")
        #expect(DeviceTypeOverrides.get(second, router: "router-a:443", mac: "aa:bb:cc:dd:ee:ff") == .tablet)
        #expect(DeviceTypeOverrides.get(second, router: "router-b:443", mac: "AA:BB:CC:DD:EE:FF") == .phone)
        #expect(DeviceTypeOverrides.get(second, router: "router-a:443", mac: "00:00:00:00:00:01") == nil)
        let reset = DeviceTypeOverrides.setting(nil, in: second, router: "router-a:443", mac: "aa:bb:cc:dd:ee:ff")
        #expect(DeviceTypeOverrides.get(reset, router: "router-a:443", mac: "aa:bb:cc:dd:ee:ff") == nil)
        #expect(DeviceTypeOverrides.get(reset, router: "router-b:443", mac: "aa:bb:cc:dd:ee:ff") == .phone)
    }

    @Test func invalidStorageFallsBackToAutomatic() {
        #expect(DeviceTypeOverrides.get("not json", router: "r", mac: "m") == nil)
        #expect(DeviceTypeOverrides.get("{\"r|m\":\"unknown\"}", router: "r", mac: "m") == nil)
    }
    @Test func inferenceIsSharedAndOverridesWin() {
        let client = RouterClient(mac: "aa:bb:cc:dd:ee:ff", name: "iphone-17", hasName: true,
                                  ipv4: [], ipv6: [], network: nil, ssid: "wifi", wirelessInterface: nil,
                                  signal: nil, txRate: nil, rxRate: nil, connectedSeconds: nil,
                                  leaseIPv4: nil, leaseExpires: nil, policy: nil)
        #expect(DeviceType.inferred(client) == .phone)
        #expect(DeviceType.icon(for: client, override: nil) == "iphone")
        #expect(DeviceType.icon(for: client, override: .tablet) == "ipad")
    }

}
