import Foundation

extension URLSession: NetworkSessionProtocol {

    public func data(for apiRequestSetup: ApiSetupProtocol) async throws -> (Data, URLResponse) {
        let request = try apiRequestSetup.request
        let (data, response) = try await data(for: request)
        try NetworkValidation.validate(
            data: data,
            response: response,
            reporting: apiRequestSetup.failureReporting
        )
        return (data, response)
    }

    public func dataWithUnauthorizedRefreshRetry(
        apiAccessProvider: ApisGatewayProtocol,
        buildEndpoint: (String) -> ApiSetupProtocol
    ) async throws -> (Data, URLResponse) {
        try await performWithTokenRefresh(apiAccessProvider: apiAccessProvider, buildEndpoint: buildEndpoint)
    }

}
