import Foundation
import Testing

@testable import woydo

@Suite struct ErrorReportingTests {
    @Test(arguments: [
        (-1003, "WY-101"), (-1006, "WY-101"), (-1004, "WY-102"), (-1009, "WY-103"),
        (-1005, "WY-104"), (-1001, "WY-105"), (-1200, "WY-106"), (-1202, "WY-107"),
        (-1011, "WY-108"), (-999, "WY-108"),
    ])
    func loginExposesDistinctURLSessionErrors(_ nativeCode: Int, _ appCode: String) async throws {
        let client = try makeClient(stubPath: "/native-\(abs(nativeCode))")
        do {
            try await client.login()
            Issue.record("Expected URLSession to fail")
        } catch let error as UbusError {
            #expect(error.code.rawValue == appCode)
            #expect(error.raw == "NSURLErrorDomain \(nativeCode) · NSPOSIXErrorDomain 61")
        }
    }

    @Test func loginCancellationDoesNotBecomeAConnectionError() async throws {
        let client = try makeClient(stubPath: "/native-999")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await client.login()
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func certificateConfirmationTakesPriorityOverNativeCancellation() {
        let error = HTTPTransport.failure(for: URLError(.cancelled), certificateConfirmation: "AA", taskIsCancelled: true)
        #expect(error as? UbusError == .certificateTrust(fingerprint: "AA", detail: "NSURLErrorDomain -999"))
        let dns = HTTPTransport.failure(for: URLError(.cannotFindHost), certificateConfirmation: "AA")
        #expect((dns as? UbusError)?.code == .dns)
    }

    @Test func httpStatusAndRPCStatusSurviveWithoutServerText() async throws {
        let http = try makeClient(stubPath: "/http-503")
        await #expect(throws: UbusError.httpStatus(503)) { try await http.login() }
        let rpc = try makeClient(stubPath: "/rpc-error")
        await #expect(throws: UbusError.server(.jsonRPC(-32700))) { try await rpc.login() }
        let ubus = try makeClient(stubPath: "/ubus-error")
        await #expect(throws: UbusError.wrongPassword) { try await ubus.login() }
    }

    @Test @MainActor func displayUsesStableCodeAndIgnoresCancellation() throws {
        let error = URLError(.cannotConnectToHost, userInfo: [NSLocalizedDescriptionKey: "payload-secret"])
        let mapped = HTTPTransport.failure(for: error, certificateConfirmation: nil)
        let failure = try #require(AppModel.Failure(mapped, fallback: "app.login_failed"))
        #expect(failure.summary.hasSuffix("[WY-102]"))
        #expect(failure.raw == "NSURLErrorDomain -1004")
        #expect(AppModel.Failure(CancellationError(), fallback: "app.login_failed") == nil)
        #expect(ErrorDiagnostic.isCancellation(CocoaError(.userCancelled)))
    }

    @Test @MainActor func loginValidationShowsTheAddressCode() async throws {
        let model = AppModel()
        model.address = "router.invalid:65536"
        await model.logIn()
        let failure = try #require(model.loginFailure)
        #expect(failure.summary.hasSuffix("[WY-301]"))
        #expect(failure.raw == "Address validation: invalidPort")
        #expect(model.phase != .ready)
    }

    @Test func pluginDiagnosticsKeepOnlyKnownReasonCodes() {
        #expect(UbusError.pluginRefusal("unknown_policy").raw.contains("unknown_policy"))
        #expect(UbusError.pluginRefusal("unrecognized-payload-secret").raw == "Router plugin rejected the request")
    }

    private func makeClient(stubPath: String) throws -> UbusClient {
        let url = try #require(URL(string: "https://router.invalid\(stubPath)"))
        let address = NormalizedAddress(https: true, host: "router.invalid", port: nil, url: url)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ErrorReportingURLProtocol.self]
        return UbusClient(transport: HTTPTransport(address: address, configuration: config), username: "test", password: "unused")
    }
}

private final class ErrorReportingURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let route = url.deletingLastPathComponent().lastPathComponent
        if let nativeCode = Int(route.replacingOccurrences(of: "native-", with: "")) {
            let error = NSError(domain: NSURLErrorDomain, code: -nativeCode, userInfo: [
                NSLocalizedDescriptionKey: "potentially sensitive context",
                NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: 61),
            ])
            client?.urlProtocol(self, didFailWithError: error)
            return
        }

        let status: Int
        let body: String
        switch route {
        case "http-503": (status, body) = (503, "unexpected response body")
        case "rpc-error": (status, body) = (200, #"{"jsonrpc":"2.0","error":{"code":-32700,"message":"payload-secret"}}"#)
        case "ubus-error": (status, body) = (200, #"{"jsonrpc":"2.0","result":[6,{"note":"payload-secret"}]}"#)
        default:
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
