import Foundation
import iOSCleanNetworkTesting
import Testing

struct JSONReaderTests {
    @Test("J1: An existing JSON resource is returned without changing its bytes")
    func readsAnExistingFileFromTheSpecifiedBundle() throws {
        let expected = Data("{\"id\":\"user-1\",\"name\":\"Example User\"}\n".utf8)

        let actual = try JSONReader.localJSON("UserResponse", in: .module)

        #expect(actual == expected)
    }

    @Test("J1: A missing JSON resource throws fileNameNotFound")
    func rejectsAMissingFile() {
        #expect(throws: JSONReader.Errors.fileNameNotFound) {
            try JSONReader.localJSON("MissingUserResponse", in: .module)
        }
    }

    @Test("J1: A nil resource name throws nilFileName")
    func rejectsANilFileName() {
        #expect(throws: JSONReader.Errors.nilFileName) {
            try JSONReader.localJSON(nil, in: .module)
        }
    }
}
