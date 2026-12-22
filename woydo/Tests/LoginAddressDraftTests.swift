import Foundation
import Testing

@testable import woydo

@Suite struct LoginAddressDraftTests {
    @Test func composesIPv4WithAndWithoutCustomPort() throws {
        var draft = LoginAddressDraft(address: "192.0.2.1")
        #expect(draft.composedAddress == "192.0.2.1")
        draft.port = "8443"
        #expect(draft.composedAddress == "192.0.2.1:8443")
        #expect(try AddressNormalizer.normalize(draft.composedAddress, https: draft.https).port == 8443)
    }

    @Test func composesBareAndBracketedIPv6WithCustomPort() throws {
        var bare = LoginAddressDraft()
        bare.host = "fd00:db8::1"
        bare.port = "9443"
        #expect(bare.composedAddress == "[fd00:db8::1]:9443")
        #expect(try AddressNormalizer.normalize(bare.composedAddress, https: true).host == "[fd00:db8::1]")

        var bracketed = LoginAddressDraft(address: "[fd00:db8::1]:8443")
        #expect(bracketed.host == "[fd00:db8::1]")
        #expect(bracketed.port == "8443")
        #expect(bracketed.composedAddress == "[fd00:db8::1]:8443")
    }

    @Test func pastedURLSetsSchemeAndPreservesCustomPort() throws {
        var draft = LoginAddressDraft(address: "https://[fd00:db8::1]:8443/cgi-bin/luci", https: false)
        #expect(draft.https)
        #expect(draft.host == "[fd00:db8::1]")
        #expect(draft.port == "8443")
        #expect(draft.composedAddress == "[fd00:db8::1]:8443")

        draft = LoginAddressDraft(address: "http://192.0.2.1/cgi-bin/luci")
        #expect(!draft.https)
        #expect(draft.port == "80")
        #expect(draft.composedAddress == "192.0.2.1")
    }

    @Test func protocolChangeUpdatesDefaultsButPreservesCustomPort() {
        var draft = LoginAddressDraft(address: "192.0.2.1")
        draft.selectProtocol(false)
        #expect(!draft.https)
        #expect(draft.port == "80")
        draft.selectProtocol(true)
        #expect(draft.https)
        #expect(draft.port == "443")

        draft.port = "8443"
        draft.selectProtocol(false)
        #expect(!draft.https)
        #expect(draft.port == "8443")
    }

    @Test func emptyDraftUsesSelectedProtocolDefaultPort() {
        #expect(LoginAddressDraft(https: true).port == "443")
        #expect(LoginAddressDraft(https: false).port == "80")
    }

    @Test func typingURLOrHostPortSplitsIntoFields() {
        var draft = LoginAddressDraft()
        draft.updateHost("http://router.example:8080/cgi-bin/luci")
        #expect(draft.host == "router.example")
        #expect(draft.port == "8080")
        #expect(!draft.https)

        draft.updateHost("192.0.2.1:443")
        #expect(draft.host == "192.0.2.1")
        #expect(draft.port == "443")
        #expect(!draft.https)
    }

    @Test func invalidPortRemainsSubjectToAddressValidation() {
        var draft = LoginAddressDraft(address: "192.0.2.1")
        draft.port = "70000"
        #expect(throws: AddressError.invalidPort) {
            try AddressNormalizer.normalize(draft.composedAddress, https: draft.https)
        }
    }
}
