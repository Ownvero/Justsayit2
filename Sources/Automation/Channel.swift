import CryptoKit
import Foundation
import Network
import Security

enum ChannelError: Error { case credential, invalid, disconnected }

/// The app creates a fresh 256-bit key on each explicit enable. The CLI
/// reads it only when invoked. Neither process puts credentials in argv.
enum FormatCredentials {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "Just Say It 2 · Local formatting",
         kSecAttrAccount as String: "format-v1",
         kSecAttrSynchronizable as String: false]
    }

    static func renew() throws -> SymmetricKey {
        let key = SymmetricKey(size: .bits256)
        let value = key.withUnsafeBytes { Data($0) }
        let change = [kSecValueData as String: value]
        var status = SecItemAdd(query.merging(change) { _, new in new } as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(query as CFDictionary, change as CFDictionary)
        }
        guard status == errSecSuccess else { throw ChannelError.credential }
        return key
    }

    static func read() throws -> SymmetricKey {
        var lookup = query
        lookup[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, data.count == 32 else { throw ChannelError.credential }
        return SymmetricKey(data: data)
    }
}

/// A connection serves exactly one format call. Authenticated direction
/// and a new per-connection challenge prevent replay and reflection.
enum FormatChannel {
    static let port: NWEndpoint.Port = 49714
    static let requestLimit = 16_384
    private static let responseLimit = 65_536
    private static let overhead = 28 // 12-byte nonce and 16-byte GCM tag

    private static func context(_ challenge: Data, reply: Bool) throws -> Data {
        guard challenge.count == 32 else { throw ChannelError.invalid }
        return Data((reply ? "jsi/1/reply" : "jsi/1/format").utf8) + challenge
    }

    static func seal(_ text: String, key: SymmetricKey, challenge: Data, reply: Bool) throws -> Data {
        let payload = Data(text.utf8)
        guard payload.count <= (reply ? responseLimit : requestLimit),
              reply || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !payload.contains(0) else { throw ChannelError.invalid }
        let box = try AES.GCM.seal(payload, using: key, authenticating: context(challenge, reply: reply))
        guard let combined = box.combined else { throw ChannelError.invalid }
        return combined
    }

    static func open(_ data: Data, key: SymmetricKey, challenge: Data, reply: Bool) throws -> String {
        guard (overhead...(overhead + (reply ? responseLimit : requestLimit))).contains(data.count)
        else { throw ChannelError.invalid }
        let box = try AES.GCM.SealedBox(combined: data)
        let payload = try AES.GCM.open(box, using: key, authenticating: context(challenge, reply: reply))
        guard let text = String(data: payload, encoding: .utf8),
              reply || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !payload.contains(0) else { throw ChannelError.invalid }
        return text
    }

    static func send(_ data: Data, over connection: NWConnection, framed: Bool = true) async throws {
        var bytes = UInt32(data.count).bigEndian
        let packet = framed ? withUnsafeBytes(of: &bytes) { Data($0) } + data : data
        try await withCheckedThrowingContinuation { (completion: CheckedContinuation<Void, Error>) in
            connection.send(content: packet, completion: .contentProcessed { error in
                if let error { completion.resume(throwing: error) }
                else { completion.resume() }
            })
        }
    }

    private static func read(_ count: Int, over connection: NWConnection) async throws -> Data {
        try await withCheckedThrowingContinuation { completion in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, _ in
                guard let data, data.count == count else {
                    completion.resume(throwing: ChannelError.disconnected)
                    return
                }
                completion.resume(returning: data)
            }
        }
    }

    static func receive(over connection: NWConnection, reply: Bool) async throws -> Data {
        let count = try await read(4, over: connection).reduce(0) { ($0 << 8) | Int($1) }
        guard count >= overhead, count <= overhead + (reply ? responseLimit : requestLimit) else {
            throw ChannelError.invalid
        }
        return try await read(count, over: connection)
    }

    static func format(_ text: String, key: SymmetricKey, port: NWEndpoint.Port = port) async throws -> String {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        let connection = NWConnection(host: .ipv4(.loopback), port: port, using: parameters)
        connection.start(queue: .global(qos: .userInitiated))
        let expiry = Task {
            try await Task.sleep(for: .seconds(5))
            connection.cancel()
        }
        defer {
            expiry.cancel()
            connection.cancel()
        }
        let challenge = try await read(32, over: connection)
        let request = try seal(text, key: key, challenge: challenge, reply: false)
        try await send(request, over: connection)
        let response = try await receive(over: connection, reply: true)
        return try open(response, key: key, challenge: challenge, reply: true)
    }
}
