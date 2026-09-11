import Foundation

struct LibraryCloudOpenError: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}
