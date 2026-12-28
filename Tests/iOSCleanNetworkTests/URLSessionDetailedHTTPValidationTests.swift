import Foundation
import iOSCleanNetwork
import Testing

struct URLSessionDetailedHTTPValidationTests {
    @Test("V2: Detailed reporting preserves status, body, headers and URL through the protocol")
    func preservesDetailedFailureThroughAnExistentialSetup() async throws {
        let body = Data(#"{"code":"name_required"}"#.utf8)
        let transport = try LocalTransport([
            .http(status: 422, data: body, headers: ["X-Example": "response-value"])
        ])
        defer { transport.close() }
        let setup: any ApiSetupProtocol = TestSetup(url: transport.url, failureReporting: .httpFailure)

        do {
            _ = try await transport.session.data(for: setup)
            Issue.record("Expected an HttpFailure for status 422.")
        } catch let failure as HttpFailure {
            #expect(failure.statusCode == 422)
            #expect(failure.apiError == .undefined)
            #expect(failure.body == body)
            #expect(failure.response.statusCode == 422)
            #expect(failure.response.value(forHTTPHeaderField: "x-example") == "response-value")
            #expect(failure.response.url == transport.url)
        }
        #expect(transport.requests.count == 1)
    }

    @Test("V3: Detailed server failures preserve an empty body")
    func preservesEmptyServerFailure() async throws {
        let transport = try LocalTransport([.http(status: 501)])
        defer { transport.close() }

        do {
            _ = try await transport.session.data(
                for: TestSetup(url: transport.url, failureReporting: .httpFailure)
            )
            Issue.record("Expected an HttpFailure for status 501.")
        } catch let failure as HttpFailure {
            #expect(failure.statusCode == 501)
            #expect(failure.apiError == .serverError)
            #expect(failure.body.isEmpty)
        }
        #expect(transport.requests.count == 1)
    }

    @Test("V4: Both reporting modes preserve successful data and responses", arguments:
        [200, 201, 204, 205, 206, 299],
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func preservesSuccessfulDataAndResponse(status: Int, reporting: HttpFailureReporting) async throws {
        let expected = [204, 205].contains(status) ? Data() : Data([0x00, 0x7F, 0x80, 0xFF])
        let transport = try LocalTransport([.http(status: status, data: expected)])
        defer { transport.close() }

        let (actual, response) = try await transport.session.data(
            for: TestSetup(url: transport.url, failureReporting: reporting)
        )

        #expect(actual == expected)
        let httpResponse = try #require(response as? HTTPURLResponse)
        #expect(httpResponse.statusCode == status)
        #expect(httpResponse.url == transport.url)
        #expect(httpResponse.value(forHTTPHeaderField: "X-Test-Response") == "unchanged")
        #expect(transport.requests.count == 1)
    }

    @Test("V4: Both reporting modes reject non-HTTP responses", arguments:
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func rejectsNonHTTPResponse(reporting: HttpFailureReporting) async throws {
        let transport = try LocalTransport([.nonHTTP(data: Data([0x00, 0x80, 0xFF]))])
        defer { transport.close() }

        await #expect(throws: ApiErrors.undefined) {
            try await transport.session.data(for: TestSetup(url: transport.url, failureReporting: reporting))
        }
        #expect(transport.requests.count == 1)
    }

    @Test("V4: Both reporting modes propagate transport errors", arguments:
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func propagatesTransportFailure(reporting: HttpFailureReporting) async throws {
        let transport = try LocalTransport([.transportFailure(.timedOut)])
        defer { transport.close() }

        do {
            _ = try await transport.session.data(
                for: TestSetup(url: transport.url, failureReporting: reporting)
            )
            Issue.record("Expected the transport error.")
        } catch let error as URLError {
            #expect(error.code == .timedOut)
        }
        #expect(transport.requests.count == 1)
    }

    @Test("V4: Both reporting modes propagate request errors without sending", arguments:
        [HttpFailureReporting.apiErrors, .httpFailure]
    )
    func propagatesRequestConstructionFailureWithoutSending(reporting: HttpFailureReporting) async throws {
        let transport = try LocalTransport([])
        defer { transport.close() }
        let setup = TestSetup(
            url: transport.url,
            requestFailure: .requestConstruction,
            failureReporting: reporting
        )

        await #expect(throws: TestFailure.requestConstruction) {
            try await transport.session.data(for: setup)
        }
        #expect(transport.requests.isEmpty)
    }

    @Test("V5: Requests preserve query, method, headers and body", arguments:
        ["GET", "POST", "PUT", "PATCH", "DELETE"]
    )
    func sendsRequestBuiltBySetup(method: String) async throws {
        let transport = try LocalTransport([.http(status: 204)])
        defer { transport.close() }
        let body = method == "GET" ? nil : Data(#"{"name":"Example User"}"#.utf8)
        let setupURL = try #require(URL(string: "\(transport.url.absoluteString)?existing=kept"))
        let setup = TestSetup(
            url: setupURL,
            token: "example-token",
            method: try #require(HttpMethod(rawValue: method)),
            body: body,
            queryItems: [
                URLQueryItem(name: "display name", value: "Example User"),
                URLQueryItem(name: "filter", value: "a&b")
            ],
            additionalHeaders: ["Content-Type": "application/json", "X-Example": "request-value"]
        )
        let expectedRequest = try setup.request

        let (data, response) = try await transport.session.data(for: setup)

        #expect(data.isEmpty)
        #expect((response as? HTTPURLResponse)?.statusCode == 204)
        #expect(transport.requests.count == 1)
        let request = try #require(transport.requests.first)
        #expect(request.url == expectedRequest.url)
        let actualURL = try #require(request.url)
        #expect(URLComponents(url: actualURL, resolvingAgainstBaseURL: false)?.queryItems == [
            URLQueryItem(name: "existing", value: "kept"),
            URLQueryItem(name: "display name", value: "Example User"),
            URLQueryItem(name: "filter", value: "a&b")
        ])
        #expect(request.httpMethod == method)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer example-token")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "X-Example") == "request-value")
        #expect(request.httpBody == body)
    }

    @Test("V6: The public initializer and adapter use the same status mapping", arguments: [
        (422, ApiErrors.undefined),
        (501, ApiErrors.serverError)
    ])
    func initializerMatchesAdapter(status: Int, expected: ApiErrors) async throws {
        let body = Data(#"{"code":"name_required"}"#.utf8)
        let transport = try LocalTransport([.http(status: status, data: body)])
        defer { transport.close() }
        let response = try #require(HTTPURLResponse(
            url: transport.url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["X-Example": "response-value"]
        ))
        let constructedFailure = HttpFailure(response: response, body: body)

        #expect(constructedFailure.statusCode == status)
        #expect(constructedFailure.apiError == expected)
        #expect(constructedFailure.body == body)
        #expect(constructedFailure.response === response)
        do {
            _ = try await transport.session.data(
                for: TestSetup(url: transport.url, failureReporting: .httpFailure)
            )
            Issue.record("Expected an HttpFailure.")
        } catch let failure as HttpFailure {
            #expect(failure.statusCode == constructedFailure.statusCode)
            #expect(failure.apiError == constructedFailure.apiError)
            #expect(failure.body == constructedFailure.body)
        }
    }

    @Test("V6: The public initializer accepts a successful HTTP response")
    func initializerAcceptsSuccessfulStatus() throws {
        let url = try #require(URL(string: "https://example.com/users"))
        let response = try #require(HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        ))

        let failure = HttpFailure(response: response, body: Data())

        #expect(failure.statusCode == 200)
        #expect(failure.apiError == .undefined)
        #expect(failure.body.isEmpty)
        #expect(failure.response === response)
    }

    @Test("V7: Error descriptions expose only the status and body size")
    func descriptionDoesNotExposeResponseContents() throws {
        let body = Data(#"{"code":"name_required"}"#.utf8)
        let url = try #require(URL(string: "https://example.com/users"))
        let response = try #require(HTTPURLResponse(
            url: url,
            statusCode: 422,
            httpVersion: "HTTP/1.1",
            headerFields: ["X-Example": "example-header-value"]
        ))
        let failure = HttpFailure(response: response, body: body)

        let description = "\(failure)"

        #expect(description == failure.description)
        #expect(description.contains("422"))
        #expect(description.contains(String(body.count)))
        #expect(!description.contains("X-Example"))
        #expect(!description.contains("example-header-value"))
        #expect(!description.contains(String(decoding: body, as: UTF8.self)))
        #expect(!description.contains("name_required"))
        #expect(!description.contains(url.absoluteString))
    }
}
