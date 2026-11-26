import Foundation

extension URLSession: NetworkSessionProtocol {

    public func data(for apiRequestSetup: ApiSetupProtocol) async throws -> (Data, URLResponse) {
        let request = try apiRequestSetup.request
        let (data, response) = try await self.data(for: request)
        let validated = try NetworkValidation.validate(data: data, response: response)
        return (validated, response)
    }

    public func dataWithUnauthorizedRefreshRetry(
        apiAccessProvider: ApisGatewayProtocol,
        buildEndpoint: (String) -> ApiSetupProtocol
    ) async throws -> (Data, URLResponse) {
        do {
            let apiAccessToken = try await apiAccessProvider.apisAccessToken()
            let endpoint = buildEndpoint(apiAccessToken)

            return try await data(for: endpoint)
        } catch ApiErrors.unauthorized {
            let apiAccessToken = try await apiAccessProvider.apisAccessToken(policy: .forceRefresh)
            let endpoint = buildEndpoint(apiAccessToken)

            return try await data(for: endpoint)
        }
    }

}
