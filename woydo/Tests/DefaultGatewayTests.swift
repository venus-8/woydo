import Foundation
import Testing
@testable import woydo

struct DefaultGatewayTests {
    @Test func parsesIPv4DefaultGateway() {
        #expect(preferredIPv4(route(gateway: [192, 168, 1, 1])) == "192.168.1.1")
    }

    @Test func parsesScopedIPv6DefaultGateway() {
        #expect(preferredIPv6(routeIPv6(gateway: [0xfe, 0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xfe, 0, 0, 1])) { _ in "en1" } == "[fe80::ff:fe00:1%25en1]")
    }

    @Test func prefersEthernetGatewayOverCellularDefaultRoute() {
        let ethernet = routeIPv6(gateway: [0xfe, 0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xfe, 0, 0, 1], interfaceIndex: 4)
        let cellular = routeIPv6(gateway: [0xfe, 0x80, 0, 0, 0, 0, 0, 0, 0x12, 0x34, 0, 0, 0, 0, 0, 1], interfaceIndex: 9)
        #expect(preferredIPv6(ethernet + cellular) { $0 == 4 ? "en0" : "pdp_ip0" } == "[fe80::ff:fe00:1%25en0]")
    }

    @Test func rejectsMultipleEthernetIPv6DefaultRoutes() {
        let first = routeIPv6(gateway: [0xfe, 0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xfe, 0, 0, 1], interfaceIndex: 4)
        let second = routeIPv6(gateway: [0xfe, 0x80, 0, 0, 0, 0, 0, 0, 0x12, 0x34, 0, 0, 0, 0, 0, 1], interfaceIndex: 5)
        #expect(preferredIPv6(first + second) { $0 == 4 ? "en0" : "en1" } == nil)
    }

    @Test func ignoresVPNIPv6DefaultRoutes() {
        #expect(preferredIPv6(routeIPv6(gateway: [0xfe, 0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1], interfaceIndex: 9)) { _ in "utun0" } == nil)
    }

    @Test func parsesDefaultRouteWithEmptyNetmaskSockaddr() {
        #expect(preferredIPv4(routeWithEmptyNetmask()) == "192.168.1.1")
    }

    @Test func ignoresUnusedInterfaceAddressAfterDefaultGatewayFields() {
        var bytes = [UInt8](repeating: 0, count: 144)
        bytes[0] = 144 // rtm_msglen
        bytes[2] = 5 // RTM_VERSION
        bytes[3] = 1 // RTM_ADD
        put32(0x3, into: &bytes, at: 8) // RTF_UP | RTF_GATEWAY
        put32(0x27, into: &bytes, at: 12) // RTA_DST | RTA_GATEWAY | RTA_NETMASK | RTA_IFA
        sockaddr([0, 0, 0, 0], into: &bytes, at: 92)
        sockaddr([192, 168, 1, 1], into: &bytes, at: 108)
        // Empty netmask occupies one aligned word. The trailing IFA is irrelevant to gateway parsing.
        bytes[132] = 192 // Deliberately unusable trailing sockaddr length.
        #expect(preferredIPv4(Data(bytes)) == "192.168.1.1")
    }

    @Test func ignoresNonDefaultAndDownRoutes() {
        #expect(preferredIPv4(route(gateway: [192, 168, 1, 1], destination: [10, 0, 0, 0])) == nil)
        #expect(preferredIPv4(route(gateway: [192, 168, 1, 1], up: false)) == nil)
    }

    @Test func rejectsAmbiguousAndMalformedRouteTables() {
        let one = route(gateway: [192, 168, 1, 1])
        let two = route(gateway: [192, 168, 1, 2])
        #expect(preferredIPv4(one + two) == nil)
        #expect(preferredIPv4(Data([1, 0, 0])) == nil)
    }

    @Test func listsBothAddressFamiliesWhilePreferringIPv6() {
        let v6 = routeIPv6(gateway: [0xfd, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1])
        let v4 = route(gateway: [192, 168, 1, 1])
        let discovery = DefaultGateway.discover(ipv4: v4 + v4, ipv6: v6) { _ in "en0" }

        #expect(discovery.candidates.map(\.address) == ["[fd00::1]", "192.168.1.1"])
        #expect(discovery.candidates.map(\.family) == [.uniqueLocal, .ipv4])
        #expect(discovery.candidates.map(\.interface) == ["en0", "en0"])
        #expect(discovery.preferred == discovery.candidates.first)
    }

    @Test func offersAmbiguousScopedRoutesWithoutAutomaticallyPickingOne() {
        let first = routeIPv6(gateway: [0xfe, 0x80, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1], interfaceIndex: 4)
        let second = routeIPv6(gateway: [0xfe, 0x80, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1], interfaceIndex: 5)
        let v6 = first + second
        let discovery = DefaultGateway.discover(ipv4: nil, ipv6: v6) { $0 == 4 ? "en0" : "en1" }

        #expect(discovery.candidates.map(\.address) == ["[fe80::1%25en0]", "[fe80::1%25en1]"])
        #expect(discovery.candidates.map(\.family) == [.linkLocal, .linkLocal])
        #expect(discovery.preferred == nil)

        let v4 = route(gateway: [192, 168, 1, 1])
        let fallback = DefaultGateway.discover(ipv4: v4, ipv6: v6) { $0 == 4 ? "en0" : "en1" }
        #expect(fallback.preferred?.address == "192.168.1.1")
        #expect(fallback.candidates.count == 3)
    }

    @Test func malformedAddressFamilyDoesNotHideTheOtherFamily() {
        let v4 = route(gateway: [192, 168, 1, 1])
        let discovery = DefaultGateway.discover(ipv4: v4, ipv6: Data([1, 0, 0])) { _ in nil }

        #expect(discovery.candidates.map(\.address) == ["192.168.1.1"])
        #expect(discovery.preferred?.address == "192.168.1.1")
    }

    @Test func duplicateAddressUsesPreferredRouteInterface() {
        let address: [UInt8] = [0xfd, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]
        let cellular = routeIPv6(gateway: address, interfaceIndex: 9)
        let ethernet = routeIPv6(gateway: address, interfaceIndex: 4)
        let discovery = DefaultGateway.discover(ipv4: nil, ipv6: cellular + ethernet) {
            $0 == 4 ? "en0" : "pdp_ip0"
        }

        #expect(discovery.candidates.map(\.interface) == ["en0"])
        #expect(discovery.preferred == discovery.candidates.first)
    }

    private func preferredIPv4(_ data: Data) -> String? {
        DefaultGateway.discover(ipv4: data, ipv6: nil) { _ in nil }.preferred?.address
    }

    private func preferredIPv6(_ data: Data, interfaceName: (UInt16) -> String?) -> String? {
        DefaultGateway.discover(ipv4: nil, ipv6: data, interfaceName: interfaceName).preferred?.address
    }

    private func route(gateway: [UInt8], destination: [UInt8] = [0, 0, 0, 0], up: Bool = true) -> Data {
        var bytes = [UInt8](repeating: 0, count: 124)
        bytes[0] = 124 // rtm_msglen
        bytes[2] = 5 // RTM_VERSION
        bytes[3] = 1 // RTM_ADD
        put32(up ? 0x3 : 0x2, into: &bytes, at: 8) // RTF_UP | RTF_GATEWAY
        put32(0x3, into: &bytes, at: 12) // RTA_DST | RTA_GATEWAY
        sockaddr(destination, into: &bytes, at: 92)
        sockaddr(gateway, into: &bytes, at: 108)
        return Data(bytes)
    }

    private func routeWithEmptyNetmask() -> Data {
        var bytes = [UInt8](repeating: 0, count: 124)
        bytes[0] = 124
        bytes[2] = 5
        bytes[3] = 1
        put32(0x3, into: &bytes, at: 8)
        put32(0x7, into: &bytes, at: 12) // RTA_DST | RTA_GATEWAY | RTA_NETMASK
        sockaddr([0, 0, 0, 0], into: &bytes, at: 92)
        sockaddr([192, 168, 1, 1], into: &bytes, at: 108)
        return Data(bytes)
    }

    private func routeIPv6(gateway: [UInt8], interfaceIndex: UInt16 = 4) -> Data {
        var bytes = [UInt8](repeating: 0, count: 148)
        bytes[0] = 148
        bytes[2] = 5
        bytes[3] = 1
        bytes[4] = UInt8(interfaceIndex & 0xff)
        bytes[5] = UInt8(interfaceIndex >> 8)
        put32(0x3, into: &bytes, at: 8)
        put32(0x3, into: &bytes, at: 12)
        sockaddr6([UInt8](repeating: 0, count: 16), into: &bytes, at: 92)
        sockaddr6(gateway, into: &bytes, at: 120)
        return Data(bytes)
    }

    private func sockaddr6(_ address: [UInt8], into bytes: inout [UInt8], at offset: Int) {
        bytes[offset] = 28
        bytes[offset + 1] = 30
        bytes.replaceSubrange((offset + 8)..<(offset + 24), with: address)
    }

    private func sockaddr(_ address: [UInt8], into bytes: inout [UInt8], at offset: Int) {
        bytes[offset] = 16
        bytes[offset + 1] = 2 // AF_INET
        bytes.replaceSubrange((offset + 4)..<(offset + 8), with: address)
    }

    private func put32(_ value: UInt32, into bytes: inout [UInt8], at offset: Int) {
        for index in 0..<4 { bytes[offset + index] = UInt8((value >> (index * 8)) & 0xff) }
    }
}
