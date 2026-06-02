import Foundation
import CryptoKit

enum NetworkCacheSupport {
    static func hashPayload(_ rawJSON: String) -> String {
        let digest = SHA256.hash(data: Data(rawJSON.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func readUpdatedAtEpochMs(
        from storage: any BaseMapStylesCacheKeyValueStoring,
        key: String
    ) -> Int64 {
        if let number = storage.object(forKey: key) as? NSNumber {
            return number.int64Value
        }
        if let string = storage.string(forKey: key), let parsed = Int64(string) {
            return parsed
        }
        return 0
    }

    static func readUpdatedAtEpochMs(
        from storage: any AvailableRegionsCacheKeyValueStoring,
        key: String
    ) -> Int64 {
        if let number = storage.object(forKey: key) as? NSNumber {
            return number.int64Value
        }
        if let string = storage.string(forKey: key), let parsed = Int64(string) {
            return parsed
        }
        return 0
    }
}
