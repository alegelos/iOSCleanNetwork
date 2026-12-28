import Foundation

package enum NetworkValidation {
    static func apiError(for statusCode: Int) -> ApiErrors {
        switch statusCode {
        case 400:
            return .invalidBody
        case 401:
            return .unauthorized
        case 403:
            return .forbidden
        case 404:
            return .notFound
        case 500..<600:
            return .serverError
        default:
            return .undefined
        }
    }

    package static func validate(
        data: Data,
        response: URLResponse,
        reporting: HttpFailureReporting
    ) throws {
        guard let http = response as? HTTPURLResponse else {
            throw ApiErrors.undefined
        }
        guard !(200..<300).contains(http.statusCode) else { return }

        switch reporting {
        case .apiErrors:
            throw apiError(for: http.statusCode)
        case .httpFailure:
            throw HttpFailure(response: http, body: data)
        }
    }

    package static func isUnauthorized(_ error: any Error) -> Bool {
        (error as? ApiErrors) == .unauthorized || (error as? HttpFailure)?.statusCode == 401
    }
}
