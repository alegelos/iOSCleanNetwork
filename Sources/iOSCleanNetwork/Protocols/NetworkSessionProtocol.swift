import Foundation

/// `NetworkSessionProtocol` abstracts the network transport layer:
///
/// - **`data(for:)`**: Executes the given `ApiSetupProtocol` request by building its `URLRequest`,
///   performs it asynchronously, and returns the raw `Data` and `URLResponse`.
/// - **`dataWithUnauthorizedRefreshRetry`**: Obtains an app-supplied token and, after
///   `ApiErrors.unauthorized` or an HTTP 401 `HttpFailure`, forces one refresh and retries once.
///
/// SDK sessions honor `failureReporting`. Custom sessions choose how to honor it and may throw `HttpFailure`.
///
/// Conforming types (e.g. `URLSession`) can integrate seamlessly, enabling easy mocking or
/// alternative transports for testing or customization. A custom conformer implements
/// both methods; the protocol itself supplies no default transport or retry behavior.
public protocol NetworkSessionProtocol: AnyObject, Sendable {

    @discardableResult
    func data(for apiRequestSetup: ApiSetupProtocol) async throws -> (Data, URLResponse)

    @discardableResult
    func dataWithUnauthorizedRefreshRetry(
        apiAccessProvider: ApisGatewayProtocol,
        buildEndpoint: (String) -> ApiSetupProtocol
    ) async throws -> (Data, URLResponse)

}

package extension NetworkSessionProtocol {
    func performWithTokenRefresh(
        apiAccessProvider: ApisGatewayProtocol,
        buildEndpoint: (String) -> ApiSetupProtocol
    ) async throws -> (Data, URLResponse) {
        do {
            let token = try await apiAccessProvider.apisAccessToken()
            return try await data(for: buildEndpoint(token))
        } catch where NetworkValidation.isUnauthorized(error) {
            let token = try await apiAccessProvider.apisAccessToken(policy: .forceRefresh)
            return try await data(for: buildEndpoint(token))
        }
    }
}
