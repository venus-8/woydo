import Foundation

/// Carries one JSON-RPC request body to the router and returns the raw response body.
protocol UbusTransport: Sendable {
    func send(_ body: Data) async throws -> Data
    /// SHA-256 of the leaf certificate seen on the last TLS handshake, if any.
    var certificateSHA256: String? { get }
    var certificateNeedsConfirmation: Bool { get }
}

extension UbusTransport {
    var certificateNeedsConfirmation: Bool { false }
}

struct HTTPTransport: UbusTransport {
    private let endpoint: URL
    private let session: URLSession
    private let delegate: TrustingSessionDelegate

    init(
        address: NormalizedAddress,
        pinnedSHA256: String? = nil,
        configuration: URLSessionConfiguration = .ephemeral
    ) {
        endpoint = address.url.appendingPathComponent("ubus")
        delegate = TrustingSessionDelegate(expectedHost: address.host, pinnedSHA256: pinnedSHA256)
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    var certificateSHA256: String? { delegate.leafSHA256 }
    var certificateNeedsConfirmation: Bool { delegate.certificateNeedsConfirmation }

    func send(_ body: Data) async throws -> Data {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw UbusError.notUbusEndpoint("Not an HTTP response")
            }
            guard http.statusCode == 200 else {
                throw UbusError.httpStatus(http.statusCode)
            }
            return data
        } catch let error as UbusError {
            throw error
        } catch let error as URLError {
            let confirmation = delegate.certificateNeedsConfirmation ? delegate.leafSHA256 : nil
            throw Self.failure(for: error, certificateConfirmation: confirmation, taskIsCancelled: Task.isCancelled)
        } catch {
            if ErrorDiagnostic.isCancellation(error) { throw CancellationError() }
            throw UbusError.transport(ErrorDiagnostic.detail(error))
        }
    }

    static func failure(
        for error: URLError, certificateConfirmation: String?, taskIsCancelled: Bool = false
    ) -> any Error {
        let underlying = ((error as NSError).userInfo[NSUnderlyingErrorKey] as? Error).map(ErrorDiagnostic.detail)
        let failure = UbusError.network(error.code, underlying: underlying)
        // The delegate can cancel its challenge to request confirmation. Keep that reason.
        if let certificateConfirmation,
           failure.code == .certificate || failure.code == .tls || error.code == .cancelled {
            return UbusError.certificateTrust(fingerprint: certificateConfirmation, detail: failure.raw)
        }
        if error.code == .cancelled, taskIsCancelled { return CancellationError() }
        return failure
    }
}
