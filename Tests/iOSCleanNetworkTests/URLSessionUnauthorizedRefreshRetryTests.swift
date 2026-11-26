import Foundation
import iOSCleanNetwork
import Testing

struct URLSessionUnauthorizedRefreshRetryTests {
    @Test
    func refreshesOnceAndRebuildsAuthorizationAfterUnauthorized() async throws {
        let expected = Data([0x00, 0x80, 0xFF])
        let transport = try LocalTransport([
            .http(status: 401),
            .http(status: 201, data: expected),
        ])
        defer { transport.close() }
        let gateway = RecordingTokenGateway([.success("cached-token"), .success("refreshed-token")])

        let (actual, response) = try await transport.dataWithUnauthorizedRefreshRetry(using: gateway)

        #expect(actual == expected)
        #expect((response as? HTTPURLResponse)?.statusCode == 201)
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(transport.authorizationHeaders == ["Bearer cached-token", "Bearer refreshed-token"])
    }

    @Test
    func propagatesSecondUnauthorizedWithoutAThirdAttempt() async throws {
        let transport = try LocalTransport([.http(status: 401), .http(status: 401)])
        defer { transport.close() }
        let gateway = RecordingTokenGateway([.success("cached-token"), .success("refreshed-token")])

        await #expect(throws: ApiErrors.unauthorized) {
            try await transport.dataWithUnauthorizedRefreshRetry(using: gateway)
        }
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(transport.authorizationHeaders == ["Bearer cached-token", "Bearer refreshed-token"])
    }

    @Test
    func doesNotRefreshAfterInitialSuccess() async throws {
        let expected = Data("success".utf8)
        let transport = try LocalTransport([.http(status: 200, data: expected)])
        defer { transport.close() }
        let gateway = RecordingTokenGateway([.success("cached-token")])

        let (actual, response) = try await transport.dataWithUnauthorizedRefreshRetry(using: gateway)

        #expect(actual == expected)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(await gateway.policies == [.useCache(minTTL: 180)])
        #expect(transport.authorizationHeaders == ["Bearer cached-token"])
    }

    @Test
    func doesNotRefreshForOtherHTTPFailures() async throws {
        let transport = try LocalTransport([.http(status: 403)])
        defer { transport.close() }
        let gateway = RecordingTokenGateway([.success("cached-token")])

        await #expect(throws: ApiErrors.forbidden) {
            try await transport.dataWithUnauthorizedRefreshRetry(using: gateway)
        }
        #expect(await gateway.policies == [.useCache(minTTL: 180)])
        #expect(transport.authorizationHeaders == ["Bearer cached-token"])
    }

    @Test
    func propagatesRefreshFailureWithoutSendingAnotherRequest() async throws {
        let transport = try LocalTransport([.http(status: 401)])
        defer { transport.close() }
        let gateway = RecordingTokenGateway([
            .success("cached-token"),
            .failure(TestFailure.tokenRefresh),
        ])

        await #expect(throws: TestFailure.tokenRefresh) {
            try await transport.dataWithUnauthorizedRefreshRetry(using: gateway)
        }
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(transport.authorizationHeaders == ["Bearer cached-token"])
    }

    @Test
    func refreshesWhenInitialTokenAcquisitionIsUnauthorized() async throws {
        let expected = Data("success".utf8)
        let transport = try LocalTransport([.http(status: 200, data: expected)])
        defer { transport.close() }
        let gateway = RecordingTokenGateway([
            .failure(ApiErrors.unauthorized),
            .success("refreshed-token"),
        ])

        let (actual, response) = try await transport.dataWithUnauthorizedRefreshRetry(using: gateway)

        #expect(actual == expected)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(transport.authorizationHeaders == ["Bearer refreshed-token"])
    }
}
