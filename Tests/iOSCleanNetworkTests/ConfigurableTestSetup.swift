import Foundation
import iOSCleanNetwork

struct TestSetup: ApiSetupProtocol {
    let url: URL
    var token: String? = nil
    var requestFailure: TestFailure? = nil
    var method: HttpMethod = .get
    var body: Data? = nil
    var queryItems: [URLQueryItem] = []
    var additionalHeaders: [String: String] = [:]
    var failureReporting: HttpFailureReporting = .apiErrors

    var request: URLRequest {
        get throws {
            if let requestFailure {
                throw requestFailure
            }
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                throw ApiErrors.invalidUrl
            }
            if !queryItems.isEmpty {
                components.queryItems = (components.queryItems ?? []) + queryItems
            }
            guard let requestURL = components.url else {
                throw ApiErrors.invalidUrl
            }
            var request = URLRequest(url: requestURL)
            request.httpMethod = method.rawValue
            request.allHTTPHeaderFields = headers
            request.httpBody = body
            return request
        }
    }

    var path: String { url.path }
    var headers: [String: String] {
        var result = additionalHeaders
        if let token {
            result["Authorization"] = "Bearer \(token)"
        }
        return result
    }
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

extension LocalTransport {
    func dataWithUnauthorizedRefreshRetry(
        using gateway: RecordingTokenGateway,
        failureReporting: HttpFailureReporting = .apiErrors
    ) async throws -> (Data, URLResponse) {
        try await session.dataWithUnauthorizedRefreshRetry(apiAccessProvider: gateway) { token in
            TestSetup(url: url, token: token, failureReporting: failureReporting)
        }
    }
}
