import Foundation
import iOSCleanNetwork
import Testing

struct URLSessionUnauthorizedRefreshRetryTests {
    @Test("R1/R2: One unauthorized response refreshes once and rebuilds the request", arguments:
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func refreshesOnceAndRebuildsAuthorizationAfterUnauthorized(reporting: HttpFailureReporting) async throws {
        let expected = Data([0x00, 0x80, 0xFF])
        let transport = try LocalTransport([
            .http(status: 401),
            .http(status: 200, data: expected)
        ])
        defer { transport.close() }
        let gateway = RecordingTokenGateway([.success("cached-token"), .success("refreshed-token")])

        let (actual, response) = try await transport.dataWithUnauthorizedRefreshRetry(
            using: gateway,
            failureReporting: reporting
        )

        #expect(actual == expected)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(transport.requests.count == 2)
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(transport.authorizationHeaders == ["Bearer cached-token", "Bearer refreshed-token"])
    }

    @Test("R1/R2: A second unauthorized response propagates without another retry", arguments:
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func propagatesSecondUnauthorizedWithoutAThirdAttempt(reporting: HttpFailureReporting) async throws {
        let body = Data(#"{"code":"name_required"}"#.utf8)
        let transport = try LocalTransport([
            .http(status: 401),
            .http(status: 401, data: body, headers: ["X-Example": "second-attempt"])
        ])
        defer { transport.close() }
        let gateway = RecordingTokenGateway([.success("cached-token"), .success("refreshed-token")])

        do {
            _ = try await transport.dataWithUnauthorizedRefreshRetry(using: gateway, failureReporting: reporting)
            Issue.record("Expected the second unauthorized response to propagate.")
        } catch {
            switch reporting {
            case .apiErrors:
                #expect(error as? ApiErrors == .unauthorized)
            case .httpFailure:
                let failure = try #require(error as? HttpFailure)
                #expect(failure.statusCode == 401)
                #expect(failure.apiError == .unauthorized)
                #expect(failure.body == body)
                #expect(failure.response.value(forHTTPHeaderField: "X-Example") == "second-attempt")
            }
        }
        #expect(transport.requests.count == 2)
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(transport.authorizationHeaders == ["Bearer cached-token", "Bearer refreshed-token"])
    }

    @Test("R1/R2: Successful requests do not refresh", arguments:
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func doesNotRefreshAfterInitialSuccess(reporting: HttpFailureReporting) async throws {
        let expected = Data("success".utf8)
        let transport = try LocalTransport([.http(status: 200, data: expected)])
        defer { transport.close() }
        let gateway = RecordingTokenGateway([.success("cached-token")])

        let (actual, response) = try await transport.dataWithUnauthorizedRefreshRetry(
            using: gateway,
            failureReporting: reporting
        )

        #expect(actual == expected)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(await gateway.policies == [.useCache(minTTL: 180)])
        #expect(transport.authorizationHeaders == ["Bearer cached-token"])
    }

    @Test("R1/R2: Other HTTP failures do not refresh", arguments:
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func doesNotRefreshForOtherHTTPFailures(reporting: HttpFailureReporting) async throws {
        let transport = try LocalTransport([.http(status: 403)])
        defer { transport.close() }
        let gateway = RecordingTokenGateway([.success("cached-token")])

        do {
            _ = try await transport.dataWithUnauthorizedRefreshRetry(using: gateway, failureReporting: reporting)
            Issue.record("Expected the forbidden response to propagate.")
        } catch {
            switch reporting {
            case .apiErrors:
                #expect(error as? ApiErrors == .forbidden)
            case .httpFailure:
                let failure = try #require(error as? HttpFailure)
                #expect(failure.statusCode == 403)
                #expect(failure.apiError == .forbidden)
            }
        }
        #expect(await gateway.policies == [.useCache(minTTL: 180)])
        #expect(transport.authorizationHeaders == ["Bearer cached-token"])
    }

    @Test("R1/R2: Token refresh errors propagate without sending another request", arguments:
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func propagatesRefreshFailureWithoutSendingAnotherRequest(reporting: HttpFailureReporting) async throws {
        let transport = try LocalTransport([.http(status: 401)])
        defer { transport.close() }
        let gateway = RecordingTokenGateway([
            .success("cached-token"),
            .failure(TestFailure.tokenRefresh)
        ])

        await #expect(throws: TestFailure.tokenRefresh) {
            try await transport.dataWithUnauthorizedRefreshRetry(using: gateway, failureReporting: reporting)
        }
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(transport.authorizationHeaders == ["Bearer cached-token"])
    }

    @Test("R1/R2: An unauthorized ApiErrors from the token gateway forces one refresh", arguments:
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func refreshesWhenInitialTokenAcquisitionIsUnauthorized(reporting: HttpFailureReporting) async throws {
        let expected = Data("success".utf8)
        let transport = try LocalTransport([.http(status: 200, data: expected)])
        defer { transport.close() }
        let gateway = RecordingTokenGateway([
            .failure(ApiErrors.unauthorized),
            .success("refreshed-token")
        ])

        let (actual, response) = try await transport.dataWithUnauthorizedRefreshRetry(
            using: gateway,
            failureReporting: reporting
        )

        #expect(actual == expected)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(transport.authorizationHeaders == ["Bearer refreshed-token"])
    }

    @Test("R1/R2: An unauthorized HttpFailure from the token gateway forces one refresh", arguments:
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func refreshesWhenInitialTokenAcquisitionHasDetailedUnauthorized(reporting: HttpFailureReporting) async throws {
        let expected = Data("success".utf8)
        let transport = try LocalTransport([.http(status: 200, data: expected)])
        defer { transport.close() }
        let response = try #require(HTTPURLResponse(
            url: transport.url,
            statusCode: 401,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        ))
        let failure = HttpFailure(response: response, body: Data(#"{"code":"name_required"}"#.utf8))
        let gateway = RecordingTokenGateway([
            .failure(failure),
            .success("refreshed-token")
        ])

        let (actual, actualResponse) = try await transport.dataWithUnauthorizedRefreshRetry(
            using: gateway,
            failureReporting: reporting
        )

        #expect(actual == expected)
        #expect((actualResponse as? HTTPURLResponse)?.statusCode == 200)
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(transport.requests.count == 1)
        #expect(transport.authorizationHeaders == ["Bearer refreshed-token"])
    }

    @Test("R1/R2: A second unauthorized HttpFailure from the token gateway propagates", arguments:
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func propagatesSecondDetailedUnauthorizedFromTokenGateway(reporting: HttpFailureReporting) async throws {
        let transport = try LocalTransport([])
        defer { transport.close() }
        let response = try #require(HTTPURLResponse(
            url: transport.url,
            statusCode: 401,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        ))
        let expected = HttpFailure(response: response, body: Data(#"{"code":"name_required"}"#.utf8))
        let gateway = RecordingTokenGateway([.failure(expected), .failure(expected)])

        do {
            _ = try await transport.dataWithUnauthorizedRefreshRetry(using: gateway, failureReporting: reporting)
            Issue.record("Expected the second token acquisition error to propagate.")
        } catch let failure as HttpFailure {
            #expect(failure.statusCode == 401)
            #expect(failure.apiError == .unauthorized)
            #expect(failure.body == expected.body)
            #expect(failure.response === response)
        }
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(transport.requests.isEmpty)
    }

    @Test("R1/R2: Other HttpFailure statuses from the token gateway do not refresh", arguments:
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func propagatesOtherDetailedTokenFailuresWithoutRefresh(reporting: HttpFailureReporting) async throws {
        let transport = try LocalTransport([])
        defer { transport.close() }
        let response = try #require(HTTPURLResponse(
            url: transport.url,
            statusCode: 403,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        ))
        let expected = HttpFailure(response: response, body: Data(#"{"code":"name_required"}"#.utf8))
        let gateway = RecordingTokenGateway([.failure(expected)])

        do {
            _ = try await transport.dataWithUnauthorizedRefreshRetry(using: gateway, failureReporting: reporting)
            Issue.record("Expected the token acquisition error to propagate.")
        } catch let failure as HttpFailure {
            #expect(failure.statusCode == 403)
            #expect(failure.apiError == .forbidden)
            #expect(failure.body == expected.body)
            #expect(failure.response === response)
        }
        #expect(await gateway.policies == [.useCache(minTTL: 180)])
        #expect(transport.requests.isEmpty)
    }
}
