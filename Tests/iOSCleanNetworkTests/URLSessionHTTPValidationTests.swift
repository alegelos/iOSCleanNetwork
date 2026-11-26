import Foundation
import iOSCleanNetwork
import Testing

struct URLSessionHTTPValidationTests {
    @Test(arguments: [200, 201, 204, 206, 299])
    func preservesSuccessfulDataAndResponse(status: Int) async throws {
        let expected = status == 204 ? Data() : Data([0x00, 0x7F, 0x80, 0xFF])
        let transport = try LocalTransport([.http(status: status, data: expected)])
        defer { transport.close() }

        let (actual, response) = try await transport.session.data(for: TestSetup(url: transport.url))

        #expect(actual == expected)
        let httpResponse = try #require(response as? HTTPURLResponse)
        #expect(httpResponse.statusCode == status)
        #expect(httpResponse.url == transport.url)
        #expect(httpResponse.value(forHTTPHeaderField: "X-Test-Response") == "unchanged")
        #expect(transport.requests.count == 1)
    }

    @Test(arguments: [
        (199, ApiErrors.undefined),
        (300, ApiErrors.undefined),
        (400, ApiErrors.invalidBody),
        (401, ApiErrors.unauthorized),
        (402, ApiErrors.undefined),
        (403, ApiErrors.forbidden),
        (404, ApiErrors.notFound),
        (405, ApiErrors.undefined),
        (499, ApiErrors.undefined),
        (500, ApiErrors.serverError),
        (503, ApiErrors.serverError),
        (599, ApiErrors.serverError),
        (600, ApiErrors.undefined),
    ])
    func mapsHTTPFailures(status: Int, expected: ApiErrors) async throws {
        let transport = try LocalTransport([.http(status: status, data: Data("failure".utf8))])
        defer { transport.close() }

        await #expect(throws: expected) {
            try await transport.session.data(for: TestSetup(url: transport.url))
        }
        #expect(transport.requests.count == 1)
    }

    @Test
    func rejectsNonHTTPResponse() async throws {
        let transport = try LocalTransport([.nonHTTP(data: Data("response".utf8))])
        defer { transport.close() }

        await #expect(throws: ApiErrors.undefined) {
            try await transport.session.data(for: TestSetup(url: transport.url))
        }
        #expect(transport.requests.count == 1)
    }

    @Test
    func propagatesTransportFailure() async throws {
        let transport = try LocalTransport([.transportFailure(.timedOut)])
        defer { transport.close() }

        await #expect {
            try await transport.session.data(for: TestSetup(url: transport.url))
        } throws: { error in
            (error as? URLError)?.code == .timedOut
        }
        #expect(transport.requests.count == 1)
    }

    @Test
    func propagatesRequestConstructionFailureWithoutSending() async throws {
        let transport = try LocalTransport([])
        defer { transport.close() }
        let setup = TestSetup(url: transport.url, requestFailure: .requestConstruction)

        await #expect(throws: TestFailure.requestConstruction) {
            try await transport.session.data(for: setup)
        }
        #expect(transport.requests.isEmpty)
    }
}
