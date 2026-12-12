import CommonCrypto
import CryptoKit
import Foundation

private enum Archive {
    static let magic = Data("JSI2H01".utf8)
    static func key(_ passphrase: String, salt: Data) throws -> SymmetricKey {
        guard passphrase.count >= 12, passphrase.utf8.count <= 4096 else { throw StorageFailure.invalid }
        var bytes = [UInt8](repeating: 0, count: 32)
        defer { _ = bytes.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) } }
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), passphrase, passphrase.utf8.count,
            Array(salt), salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &bytes, 32)
        guard status == kCCSuccess else { throw StorageFailure.invalid }
        return SymmetricKey(data: bytes)
    }
}

extension LocalStore {
    func sealHistory(password: String) throws -> Data {
        let plain = try JSONEncoder().encode(search("", limit: -1))
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let header = Archive.magic + salt
        let key = try Archive.key(password, salt: salt)
        guard let body = try AES.GCM.seal(plain, using: key, authenticating: header).combined else {
            throw StorageFailure.invalid
        }
        return header + body
    }

    func restoreHistory(_ data: Data, password: String) throws {
        let offset = Archive.magic.count + 16
        guard data.starts(with: Archive.magic), data.count > offset + 28 else { throw StorageFailure.invalid }
        let header = data.prefix(offset)
        let key = try Archive.key(password, salt: header.suffix(16))
        let box = try AES.GCM.SealedBox(combined: data.dropFirst(offset))
        let plain = try AES.GCM.open(box, using: key, authenticating: header)
        let items = try JSONDecoder().decode([Entry].self, from: plain)
        try transaction { db in for item in items { try db.insert(item) } }
    }
}
