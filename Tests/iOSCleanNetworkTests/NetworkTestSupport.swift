import Foundation
import iOSCleanNetwork
import Testing

enum TestFailure: Error, Equatable {
    case requestConstruction
    case tokenRefresh
    case unexpectedTokenRequest
}

struct TestSetup: ApiSetupProtocol {
    let url: URL
    var token: String? = nil
    var requestFailure: TestFailure? = nil

    var request: URLRequest {
        get throws {
            if let requestFailure {
                throw requestFailure
            }
            var request = URLRequest(url: url)
            request.httpMethod = method.rawValue
            request.allHTTPHeaderFields = headers
            return request
        }
    }

    var path: String { url.path }
    var method: HttpMethod { .get }
    var headers: [String: String] {
        token.map { ["Authorization": "Bearer \($0)"] } ?? [:]
    }
    var body: Data? { nil }
    var queryItems: [URLQueryItem] { [] }
}

actor RecordingTokenGateway: ApisGatewayProtocol {
    enum RequestedPolicy: Equatable, Sendable {
        case useCache(minTTL: TimeInterval)
        case forceRefresh
    }

    private let results: [Result<String, any Error>]
    private(set) var policies: [RequestedPolicy] = []

    init(_ results: [Result<String, any Error>]) {
        self.results = results
    }

    func apisAccessToken(policy: AccessTokenPolicy) async throws -> String {
        let index = policies.count
        switch policy {
        case let .useCache(minTTL):
            policies.append(.useCache(minTTL: minTTL))
        case .forceRefresh:
            policies.append(.forceRefresh)
        }
        guard results.indices.contains(index) else {
            throw TestFailure.unexpectedTokenRequest
        }
        return try results[index].get()
    }
}

enum LocalResponse: Sendable {
    case http(status: Int, data: Data = Data())
    case nonHTTP(data: Data)
    case transportFailure(URLError.Code)
}

/// Each test owns an ephemeral session and a unique URL, so tests can run in parallel.
final class LocalTransport {
    let url: URL
    let session: URLSession

    init(_ responses: [LocalResponse]) throws {
        url = try #require(URL(string: "https://example.com/tests/\(UUID().uuidString)"))
        ScriptedURLProtocol.scenarios.register(responses, for: url)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ScriptedURLProtocol.self]
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 2
        configuration.timeoutIntervalForResource = 5
        session = URLSession(configuration: configuration)
    }

    var requests: [URLRequest] {
        ScriptedURLProtocol.scenarios.requests(for: url)
    }

    var authorizationHeaders: [String?] {
        requests.map { $0.value(forHTTPHeaderField: "Authorization") }
    }

    func dataWithUnauthorizedRefreshRetry(using gateway: RecordingTokenGateway) async throws -> (Data, URLResponse) {
        try await session.dataWithUnauthorizedRefreshRetry(apiAccessProvider: gateway) { token in
            TestSetup(url: url, token: token)
        }
    }

    func close() {
        session.invalidateAndCancel()
        ScriptedURLProtocol.scenarios.remove(for: url)
    }
}

// URLProtocol callbacks and test assertions can run on different threads. Every read
// and write of the only mutable state is protected by this lock.
private final class ScenarioRegistry: @unchecked Sendable {
    private struct Scenario {
        let responses: [LocalResponse]
        var requests: [URLRequest] = []
    }

    private let lock = NSLock()
    private var scenarios: [URL: Scenario] = [:]

    func register(_ responses: [LocalResponse], for url: URL) {
        lock.withLock {
            scenarios[url] = Scenario(responses: responses)
        }
    }

    func response(for request: URLRequest) -> LocalResponse {
        lock.withLock {
            guard let url = request.url, var scenario = scenarios[url] else {
                return .transportFailure(.resourceUnavailable)
            }
            let index = scenario.requests.count
            scenario.requests.append(request)
            scenarios[url] = scenario

            // Record excess requests, then fail with a non-401 error instead of
            // repeating the last response and potentially hiding an extra retry.
            guard scenario.responses.indices.contains(index) else {
                return .transportFailure(.resourceUnavailable)
            }
            return scenario.responses[index]
        }
    }

    func requests(for url: URL) -> [URLRequest] {
        lock.withLock { scenarios[url]?.requests ?? [] }
    }

    func remove(for url: URL) {
        _ = lock.withLock { scenarios.removeValue(forKey: url) }
    }
}

// No additional mutable instance state; the shared registry synchronizes all access.
private final class ScriptedURLProtocol: URLProtocol, @unchecked Sendable {
    static let scenarios = ScenarioRegistry()

    override class func canInit(with request: URLRequest) -> Bool {
        // Catch every request on these sessions: a bad URL must never reach the network.
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let data: Data
        let response: URLResponse
        switch Self.scenarios.response(for: request) {
        case let .http(status, body):
            guard let httpResponse = HTTPURLResponse(
                url: url,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: ["X-Test-Response": "unchanged"]
            ) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            data = body
            response = httpResponse
        case let .nonHTTP(body):
            data = body
            response = URLResponse(
                url: url,
                mimeType: "application/octet-stream",
                expectedContentLength: body.count,
                textEncodingName: nil
            )
        case let .transportFailure(code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
