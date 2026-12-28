import Foundation

/// How `data(for:)` reports a non-2xx HTTP response.
public enum HttpFailureReporting: Sendable {
    /// Throw the status-based `ApiErrors` value. This is the default.
    case apiErrors
    /// Throw an `HttpFailure` with the response and its body.
    case httpFailure
}

/// A non-2xx HTTP response, with what the server sent.
public struct HttpFailure: Error, Sendable, CustomStringConvertible {
    /// The error the SDK reports for this status by default.
    public let apiError: ApiErrors
    public let statusCode: Int
    /// The bytes received from the server. Empty when the response had no body.
    public let body: Data
    /// The original response, including its headers and URL.
    public let response: HTTPURLResponse

    /// Derives both codes from the response. A success status maps to `.undefined`.
    public init(response: HTTPURLResponse, body: Data) {
        self.apiError = NetworkValidation.apiError(for: response.statusCode)
        self.statusCode = response.statusCode
        self.body = body
        self.response = response
    }

    /// Only the status and the body size are safe to include in this description.
    public var description: String {
        "HTTP \(statusCode) (\(body.count) bytes)"
    }
}
