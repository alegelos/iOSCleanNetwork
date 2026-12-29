import Foundation
import iOSCleanNetwork

/// Builds and records requests without contacting a server. Each call consumes the
/// next planned response or returns the Setup's fixture with HTTP status 200.
/// HTTP failures follow the same reporting policy as the SDK's URLSession adapter.
public final class MockedURLSession: NetworkSessionProtocol {

    // The lock protects every access to the request history and the response queue.
    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var requests: [URLRequest] = []
        private var responses: [Response] = []

        var receivedRequests: [URLRequest] {
            lock.withLock { requests }
        }

        func enqueue(_ answers: [Response]) {
            lock.withLock { responses.append(contentsOf: answers) }
        }

        func record(_ request: URLRequest) -> Response {
            lock.withLock {
                requests.append(request)
                return responses.isEmpty ? .status(200) : responses.removeFirst()
            }
        }
    }

    private let state = State()

    public init() {}

    public func data(for apiRequestSetup: ApiSetupProtocol) async throws -> (Data, URLResponse) {
        let request = try apiRequestSetup.request
        switch state.record(request) {
        case .failure(let error):
            throw error
        case let .status(status, body, headers):
            guard let url = request.url, let response = HTTPURLResponse(
                url: url,
                statusCode: status,
                httpVersion: nil,
                headerFields: headers
            ) else {
                throw ApiErrors.invalidUrl
            }

            let data = try body ?? defaultBody(for: apiRequestSetup, status: status)
            try NetworkValidation.validate(
                data: data,
                response: response,
                reporting: apiRequestSetup.failureReporting
            )
            return (data, response)
        }
    }

    private func defaultBody(for setup: ApiSetupProtocol, status: Int) throws -> Data {
        guard (200..<300).contains(status), status != 204, status != 205 else {
            return Data()
        }
        guard let fixture = setup as? URLSessionSetupProtocol else {
            throw Errors.invalidMockedRequestSetup
        }
        return try JSONReader.localJSON(fixture.jsonFileName, in: fixture.jsonBundle)
    }

    public func dataWithUnauthorizedRefreshRetry(
        apiAccessProvider: ApisGatewayProtocol,
        buildEndpoint: (String) -> ApiSetupProtocol
    ) async throws -> (Data, URLResponse) {
        try await performWithTokenRefresh(apiAccessProvider: apiAccessProvider, buildEndpoint: buildEndpoint)
    }

}

public extension MockedURLSession {

    /// One planned answer for one call.
    enum Response: Sendable {
        /// A nil body uses the Setup's fixture for 2xx except 204 and 205.
        /// For all other statuses a nil body supplies zero bytes.
        case status(Int, body: Data? = nil, headers: [String: String] = [:])
        /// Fail before any response, as a transport error does.
        case failure(any Error)
    }

    /// A snapshot of the requests built successfully, in call order.
    var receivedRequests: [URLRequest] {
        state.receivedRequests
    }

    /// Append answers for upcoming calls in the given order, one per call.
    func enqueue(_ responses: [Response]) {
        state.enqueue(responses)
    }

    /// The variadic form of `enqueue(_:)`.
    func enqueue(_ responses: Response...) {
        enqueue(responses)
    }

    enum Errors: Error {
        case invalidMockedRequestSetup
    }
}
