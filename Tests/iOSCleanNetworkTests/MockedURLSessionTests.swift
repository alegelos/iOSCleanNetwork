import Foundation
import iOSCleanNetwork
import iOSCleanNetworkTesting
import Testing

struct MockedURLSessionTests {
    private let fixtureBody = Data("{\"id\":\"user-1\",\"name\":\"Example User\"}\n".utf8)
    private let errorBody = Data(#"{"code":"name_required"}"#.utf8)

    @Test("M1: An unplanned call returns the fixture and a real 200 response")
    func returnsFixtureWithRequestURLByDefault() async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()

        let (data, response) = try await session.data(for: FixtureSetup(setup: TestSetup(url: url)))

        #expect(data == fixtureBody)
        let httpResponse = try #require(response as? HTTPURLResponse)
        #expect(httpResponse.statusCode == 200)
        #expect(httpResponse.url == url)
        #expect(session.receivedRequests.count == 1)
    }

    @Test("M2: The recorded request preserves URL, method, headers and body")
    func recordsTheRequestBuiltByTheSetup() async throws {
        let url = try makeMockURL()
        let body = Data(#"{"name":"Example User"}"#.utf8)
        let setup = FixtureSetup(setup: TestSetup(
            url: url,
            method: .delete,
            body: body,
            queryItems: [URLQueryItem(name: "name", value: "Example User"), URLQueryItem(name: "limit", value: "1")],
            additionalHeaders: ["X-Example": "1", "Content-Type": "application/json"]
        ))
        let session = MockedURLSession()

        let (_, response) = try await session.data(for: setup)

        #expect(session.receivedRequests.count == 1)
        let request = try #require(session.receivedRequests.first)
        let expectedURL = try #require(URL(string: "https://example.com/users?name=Example%20User&limit=1"))
        #expect(request.url == expectedURL)
        #expect(request.httpMethod == "DELETE")
        #expect(request.value(forHTTPHeaderField: "x-example") == "1")
        #expect(request.value(forHTTPHeaderField: "content-type") == "application/json")
        #expect(request.httpBody == body)
        #expect(response.url == expectedURL)
    }

    @Test("M3: Request construction failure records nothing and preserves the queue")
    func requestConstructionFailureDoesNotConsumeAPlannedResponse() async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        let plannedBody = Data("planned user response".utf8)
        session.enqueue(.status(201, body: plannedBody))
        let failingSetup = FixtureSetup(setup: TestSetup(url: url, requestFailure: .requestConstruction))

        await #expect(throws: TestFailure.requestConstruction) {
            try await session.data(for: failingSetup)
        }
        #expect(session.receivedRequests.isEmpty)

        let (data, response) = try await session.data(for: FixtureSetup(setup: TestSetup(url: url)))

        #expect(data == plannedBody)
        #expect((response as? HTTPURLResponse)?.statusCode == 201)
        #expect(session.receivedRequests.count == 1)
    }

    @Test("M4: A planned HTTP error uses the default ApiErrors mapping")
    func reportsPlannedErrorsAsApiErrorsByDefault() async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        session.enqueue(.status(422, body: errorBody))

        await #expect(throws: ApiErrors.undefined) {
            try await session.data(for: FixtureSetup(setup: TestSetup(url: url), jsonFileName: "MissingUserResponse"))
        }
        #expect(session.receivedRequests.count == 1)
    }

    @Test("M4: A planned HTTP error preserves details when requested")
    func reportsPlannedErrorsAsHttpFailureWhenRequested() async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        session.enqueue(.status(422, body: errorBody, headers: ["X-Example": "1"]))
        let setup = FixtureSetup(
            setup: TestSetup(url: url, failureReporting: .httpFailure),
            jsonFileName: "MissingUserResponse"
        )

        do {
            _ = try await session.data(for: setup)
            Issue.record("Expected the planned HTTP error")
        } catch let failure as HttpFailure {
            #expect(failure.statusCode == 422)
            #expect(failure.apiError == .undefined)
            #expect(failure.body == errorBody)
            #expect(failure.response.url == url)
            #expect(failure.response.value(forHTTPHeaderField: "x-example") == "1")
        }
        #expect(session.receivedRequests.count == 1)
    }

    @Test("M5: Planned responses are consumed once in order, then calls use the fixture")
    func consumesResponsesInEnqueueOrderThenReturnsTheFixture() async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        let firstBody = Data("first user response".utf8)
        let secondBody = Data("second user response".utf8)
        session.enqueue([.status(201, body: firstBody)])
        session.enqueue(.status(202, body: secondBody))
        let setup = FixtureSetup(setup: TestSetup(url: url))

        let first = try await session.data(for: setup)
        let second = try await session.data(for: setup)
        let third = try await session.data(for: setup)

        #expect(first.0 == firstBody)
        #expect((first.1 as? HTTPURLResponse)?.statusCode == 201)
        #expect(second.0 == secondBody)
        #expect((second.1 as? HTTPURLResponse)?.statusCode == 202)
        #expect(third.0 == fixtureBody)
        #expect((third.1 as? HTTPURLResponse)?.statusCode == 200)
        #expect(session.receivedRequests.map(\.url) == [url, url, url])
    }

    @Test("M6: A planned transport failure propagates after recording the request")
    func recordsTheRequestBeforeThrowingThePlannedTransportFailure() async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        let expectedError = URLError(.notConnectedToInternet)
        session.enqueue(.failure(expectedError))

        do {
            _ = try await session.data(for: FixtureSetup(setup: TestSetup(url: url)))
            Issue.record("Expected the planned transport error")
        } catch let error as URLError {
            #expect(error == expectedError)
        }
        #expect(session.receivedRequests.map(\.url) == [url])

        let (data, response) = try await session.data(for: FixtureSetup(setup: TestSetup(url: url)))
        #expect(data == fixtureBody)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(session.receivedRequests.count == 2)
    }

    @Test("M7: Unauthorized responses force one refresh and rebuild the request", arguments: [HttpFailureReporting.apiErrors, .httpFailure])
    func refreshesOnceAfterUnauthorized(reporting: HttpFailureReporting) async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        session.enqueue(.status(401))
        let gateway = RecordingTokenGateway([.success("cached-token"), .success("refreshed-token")])

        let (data, response) = try await session.dataWithUnauthorizedRefreshRetry(apiAccessProvider: gateway) { token in
            FixtureSetup(setup: TestSetup(url: url, token: token, failureReporting: reporting))
        }

        #expect(data == fixtureBody)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(session.receivedRequests.map { $0.value(forHTTPHeaderField: "Authorization") } == [
            "Bearer cached-token",
            "Bearer refreshed-token"
        ])
    }

    @Test("M7: A second unauthorized response propagates without a third attempt", arguments: [HttpFailureReporting.apiErrors, .httpFailure])
    func propagatesSecondUnauthorizedWithoutAnotherRefresh(reporting: HttpFailureReporting) async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        session.enqueue(.status(401, body: errorBody), .status(401, body: errorBody))
        let gateway = RecordingTokenGateway([.success("cached-token"), .success("refreshed-token")])

        do {
            _ = try await session.dataWithUnauthorizedRefreshRetry(apiAccessProvider: gateway) { token in
                FixtureSetup(setup: TestSetup(url: url, token: token, failureReporting: reporting))
            }
            Issue.record("Expected the second unauthorized response to propagate")
        } catch {
            switch reporting {
            case .apiErrors:
                #expect(error as? ApiErrors == .unauthorized)
            case .httpFailure:
                let failure = try #require(error as? HttpFailure)
                #expect(failure.statusCode == 401)
                #expect(failure.apiError == .unauthorized)
                #expect(failure.body == errorBody)
            }
        }
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(session.receivedRequests.map { $0.value(forHTTPHeaderField: "Authorization") } == [
            "Bearer cached-token",
            "Bearer refreshed-token"
        ])
    }

    @Test("M7: A detailed unauthorized error from the token gateway also refreshes")
    func refreshesWhenTheTokenGatewayThrowsADetailedUnauthorizedError() async throws {
        let url = try makeMockURL()
        let response = try #require(HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil))
        let gateway = RecordingTokenGateway([
            .failure(HttpFailure(response: response, body: errorBody)),
            .success("refreshed-token")
        ])
        let session = MockedURLSession()

        let (data, actualResponse) = try await session.dataWithUnauthorizedRefreshRetry(apiAccessProvider: gateway) { token in
            FixtureSetup(setup: TestSetup(url: url, token: token))
        }

        #expect(data == fixtureBody)
        #expect((actualResponse as? HTTPURLResponse)?.statusCode == 200)
        #expect(await gateway.policies == [.useCache(minTTL: 180), .forceRefresh])
        #expect(session.receivedRequests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer refreshed-token"])
    }

    @Test("M8: Concurrent calls atomically record requests and consume planned responses")
    func concurrentCallsKeepPlannedResponsesAlignedWithRecordedRequests() async throws {
        let callCount = 128
        let plannedCount = 64

        for round in 0..<4 {
            let session = MockedURLSession()
            let gate = ConcurrentCallGate(participantCount: callCount)
            let urls = try (0..<callCount).map { try makeMockURL(path: "/items/\(round)/\($0)") }
            let plannedBodies = (0..<plannedCount).map { Data("item-response-\(round)-\($0)".utf8) }
            session.enqueue(plannedBodies.map { .status(200, body: $0) })

            let observations = try await withThrowingTaskGroup(of: MockedCallObservation.self) { group in
                for url in urls {
                    group.addTask {
                        await gate.wait()
                        let (data, response) = try await session.data(for: FixtureSetup(setup: TestSetup(url: url)))
                        return MockedCallObservation(
                            requestURL: url,
                            body: data,
                            responseURL: response.url,
                            statusCode: (response as? HTTPURLResponse)?.statusCode
                        )
                    }
                }

                var observations: [MockedCallObservation] = []
                for try await observation in group {
                    observations.append(observation)
                }
                return observations
            }

            let requests = session.receivedRequests
            #expect(requests.count == callCount)
            #expect(Set(requests.compactMap(\.url)) == Set(urls))
            #expect(observations.count == callCount)
            #expect(Set(observations.map(\.requestURL)) == Set(urls))
            #expect(observations.allSatisfy { $0.statusCode == 200 && $0.responseURL == $0.requestURL })
            #expect(observations.filter { $0.body == fixtureBody }.count == callCount - plannedCount)

            let observationsByBody = Dictionary(grouping: observations, by: \.body)
            for (index, plannedBody) in plannedBodies.enumerated() {
                let deliveries = observationsByBody[plannedBody] ?? []
                #expect(deliveries.count == 1)
                if let delivery = deliveries.first, requests.indices.contains(index) {
                    #expect(requests[index].url == delivery.requestURL)
                }
            }
        }
    }

    @Test("M9: A planned response can add headers while using the fixture")
    func returnsPlannedHeadersWithTheFixtureBody() async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        session.enqueue(.status(200, headers: ["X-Example": "1"]))

        let (data, response) = try await session.data(for: FixtureSetup(setup: TestSetup(url: url)))

        #expect(data == fixtureBody)
        let httpResponse = try #require(response as? HTTPURLResponse)
        #expect(httpResponse.statusCode == 200)
        #expect(httpResponse.value(forHTTPHeaderField: "x-example") == "1")
        #expect(httpResponse.value(forHTTPHeaderField: "X-EXAMPLE") == "1")
    }

    @Test("M10: No-content statuses do not require a fixture", arguments: [204, 205])
    func acceptsNoContentResponsesWithoutFixtureConformance(status: Int) async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        session.enqueue(.status(status))

        let (data, response) = try await session.data(for: TestSetup(url: url))

        #expect(data.isEmpty)
        #expect((response as? HTTPURLResponse)?.statusCode == status)
        #expect(response.url == url)
    }

    @Test("M10: Explicit success data does not require a fixture")
    func acceptsExplicitBodyWithoutFixtureConformance() async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        let expected = Data(#"{"id":"user-1","name":"Example User"}"#.utf8)
        session.enqueue(.status(200, body: expected))

        let (data, response) = try await session.data(for: TestSetup(url: url))

        #expect(data == expected)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
    }

    @Test("M10: HTTP errors do not require a fixture", arguments: [HttpFailureReporting.apiErrors, .httpFailure])
    func reportsHTTPErrorWithoutFixtureConformance(reporting: HttpFailureReporting) async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        session.enqueue(.status(500))

        do {
            _ = try await session.data(for: TestSetup(url: url, failureReporting: reporting))
            Issue.record("Expected the planned HTTP error")
        } catch {
            switch reporting {
            case .apiErrors:
                #expect(error as? ApiErrors == .serverError)
            case .httpFailure:
                let failure = try #require(error as? HttpFailure)
                #expect(failure.statusCode == 500)
                #expect(failure.apiError == .serverError)
                #expect(failure.body.isEmpty)
            }
        }
        #expect(session.receivedRequests.count == 1)
    }

    @Test("M10: A fixture is required when the default success body is needed")
    func requiresFixtureConformanceForAnUnplannedSuccess() async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()

        await #expect(throws: MockedURLSession.Errors.invalidMockedRequestSetup) {
            try await session.data(for: TestSetup(url: url))
        }
        #expect(session.receivedRequests.map(\.url) == [url])
    }

    @Test("A request without a URL is recorded and consumes its planned response")
    func missingURLConsumesAPlannedStatusAndThrowsInvalidURL() async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        session.enqueue(.status(201, body: Data()))

        await #expect(throws: ApiErrors.invalidUrl) {
            try await session.data(for: MissingURLSetup(seedURL: url))
        }
        #expect(session.receivedRequests.count == 1)
        #expect(session.receivedRequests.first?.url == nil)

        let (data, response) = try await session.data(for: FixtureSetup(setup: TestSetup(url: url)))
        #expect(data == fixtureBody)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(session.receivedRequests.count == 2)
    }

    @Test("A planned transport failure takes precedence over a missing request URL")
    func plannedFailureTakesPrecedenceOverMissingURL() async throws {
        let url = try makeMockURL()
        let session = MockedURLSession()
        let expectedError = URLError(.notConnectedToInternet)
        session.enqueue(.failure(expectedError))

        do {
            _ = try await session.data(for: MissingURLSetup(seedURL: url))
            Issue.record("Expected the planned transport error")
        } catch let error as URLError {
            #expect(error == expectedError)
        }
        #expect(session.receivedRequests.count == 1)
        #expect(session.receivedRequests.first?.url == nil)

        let (data, response) = try await session.data(for: FixtureSetup(setup: TestSetup(url: url)))
        #expect(data == fixtureBody)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(session.receivedRequests.count == 2)
    }
}

private func makeMockURL(path: String = "/users") throws -> URL {
    try #require(URL(string: "https://example.com\(path)"))
}

private struct FixtureSetup: ApiSetupProtocol, URLSessionSetupProtocol {
    let setup: TestSetup
    var jsonFileName = "UserResponse"

    var request: URLRequest {
        get throws { try setup.request }
    }
    var path: String { setup.path }
    var method: HttpMethod { setup.method }
    var headers: [String: String] { setup.headers }
    var body: Data? { setup.body }
    var queryItems: [URLQueryItem] { setup.queryItems }
    var failureReporting: HttpFailureReporting { setup.failureReporting }
    var jsonBundle: Bundle { .module }
}

private struct MissingURLSetup: ApiSetupProtocol {
    let seedURL: URL

    var request: URLRequest {
        var request = URLRequest(url: seedURL)
        request.url = nil
        return request
    }
    var path: String { seedURL.path }
    var method: HttpMethod { .get }
    var headers: [String: String] { [:] }
    var body: Data? { nil }
    var queryItems: [URLQueryItem] { [] }
}

private struct MockedCallObservation: Sendable {
    let requestURL: URL
    let body: Data
    let responseURL: URL?
    let statusCode: Int?
}

private actor ConcurrentCallGate {
    private let participantCount: Int
    private var arrivals = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(participantCount: Int) {
        self.participantCount = participantCount
    }

    func wait() async {
        arrivals += 1
        if arrivals == participantCount {
            for waiter in waiters {
                waiter.resume()
            }
            waiters.removeAll()
        } else {
            await withCheckedContinuation { waiters.append($0) }
        }
    }
}
