import Foundation
import Testing

@testable import woydo

@Suite struct AddressNormalizerTests {
    private func normalize(_ text: String, https: Bool = true) throws -> NormalizedAddress {
        try AddressNormalizer.normalize(text, https: https)
    }

    @Test func ipv4() throws {
        let address = try normalize("192.0.2.1")
        #expect(address.https)
        #expect(address.host == "192.0.2.1")
        #expect(address.port == nil)
        #expect(address.url.absoluteString == "https://192.0.2.1")
    }

    @Test func hostName() throws {
        let address = try normalize("router.example", https: false)
        #expect(!address.https)
        #expect(address.url.absoluteString == "http://router.example")
    }

    @Test func bareIPv6GetsBrackets() throws {
        let address = try normalize("fd00:db8::1")
        #expect(address.host == "[fd00:db8::1]")
        #expect(address.url.absoluteString == "https://[fd00:db8::1]")
    }

    @Test func bracketedIPv6() throws {
        #expect(try normalize("[fd00:db8::1]").host == "[fd00:db8::1]")
    }

    @Test func bracketedIPv6WithPort() throws {
        let address = try normalize("[fd00:db8::1]:8443")
        #expect(address.port == 8443)
        #expect(address.url.absoluteString == "https://[fd00:db8::1]:8443")
    }

    @Test func zoneIdIsPercentEncoded() throws {
        let address = try normalize("fe80::1%en0")
        #expect(address.host == "[fe80::1%25en0]")
        #expect(address.url.absoluteString == "https://[fe80::1%25en0]")
        #expect(address.url.host != nil)
    }

    @Test func alreadyEncodedZoneIsKept() throws {
        #expect(try normalize("[fe80::1%25en0]").host == "[fe80::1%25en0]")
    }

    @Test func portOnIPv4AndHostName() throws {
        #expect(try normalize("192.0.2.1:8080").port == 8080)
        #expect(try normalize("router.example:8443", https: false).url.absoluteString == "http://router.example:8443")
    }

    @Test func pastedURLSetsTheScheme() throws {
        let plain = try normalize("http://192.0.2.1/cgi-bin/luci", https: true)
        #expect(!plain.https)
        #expect(plain.url.absoluteString == "http://192.0.2.1")
        let secure = try normalize("HTTPS://[fd00:db8::1]:8443/ubus", https: false)
        #expect(secure.https)
        #expect(secure.url.absoluteString == "https://[fd00:db8::1]:8443")
    }

    @Test func whitespaceIsTrimmed() throws {
        #expect(try normalize("  192.0.2.1\n").host == "192.0.2.1")
    }

    @Test func rejectsBadInput() {
        #expect(throws: AddressError.empty) { try normalize("   ") }
        #expect(throws: AddressError.invalidPort) { try normalize("192.0.2.1:99999") }
        #expect(throws: AddressError.invalidPort) { try normalize("192.0.2.1:") }
        #expect(throws: AddressError.unsupportedScheme) { try normalize("ftp://192.0.2.1") }
        #expect(throws: AddressError.invalidHost) { try normalize("bad host") }
        #expect(throws: AddressError.invalidHost) { try normalize("[fd00:db8::1") }
    }
}
