import CryptoKit
import Foundation

/// Deterministic UUIDs keep paragraph identity stable when a partially
/// imported document is resumed or an OCR batch is added later.
enum StableIdentifier {
    static func make(documentID: UUID, key: String) -> UUID {
        var hasher = SHA256()
        hasher.update(data: withUnsafeBytes(of: documentID.uuid) { Data($0) })
        hasher.update(data: Data(key.utf8))
        let digest = Array(hasher.finalize())

        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}