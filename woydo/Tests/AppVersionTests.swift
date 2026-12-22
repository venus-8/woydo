import Testing
@testable import woydo

struct AppVersionTests {
    @Test func formatsVersionAndRevision() {
        #expect(AppVersion.format(info: ["CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "42"], revision: "abc123-dirty") == "Woydo 1.2.3 (build 42) · abc123-dirty")
    }

    @Test func missingVersionUsesPlaceholders() {
        #expect(AppVersion.format(info: nil, revision: "dev") == "Woydo ? (build ?) · dev")
    }
}
