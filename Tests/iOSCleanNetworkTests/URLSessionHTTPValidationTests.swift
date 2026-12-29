import Foundation
import iOSCleanNetwork
import Testing

struct URLSessionHTTPValidationTests {
    private static let statusMapping: [(Int, ApiErrors)] = [
        (199, ApiErrors.undefined),
        (300, ApiErrors.undefined),
        (400, ApiErrors.invalidBody),
        (401, ApiErrors.unauthorized),
        (402, ApiErrors.undefined),
        (403, ApiErrors.forbidden),
        (404, ApiErrors.notFound),
        (405, ApiErrors.undefined),
        (408, ApiErrors.undefined),
        (422, ApiErrors.undefined),
        (429, ApiErrors.undefined),
        (499, ApiErrors.undefined),
        (500, ApiErrors.serverError),
        (501, ApiErrors.serverError),
        (503, ApiErrors.serverError),
        (599, ApiErrors.serverError),
        (600, ApiErrors.undefined)
    ]

    @Test("V1: Default reporting preserves the existing HTTP status mapping", arguments: statusMapping)
    func mapsHTTPFailures(status: Int, expected: ApiErrors) async throws {
        let body = Data(#"{"code":"name_required"}"#.utf8)
        let transport = try LocalTransport([.http(status: status, data: body)])
        defer { transport.close() }

        await #expect(throws: expected) {
            try await transport.session.data(for: DefaultTestSetup(url: transport.url))
        }
        #expect(transport.requests.count == 1)
    }

}
