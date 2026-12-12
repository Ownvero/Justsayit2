import CryptoKit
import Foundation
import Network

@main struct AutomationTest {
    @MainActor static func main() async throws {
        let key = SymmetricKey(size: .bits256)
        let challenge = Data(repeating: 38, count: 32)
        let body = try FormatChannel.seal("safe local text", key: key, challenge: challenge, reply: false)
        let text = try FormatChannel.open(body, key: key, challenge: challenge, reply: false)
        precondition(text == "safe local text")
        var modified = body
        modified[modified.count - 1] ^= 1
        precondition((try? FormatChannel.open(modified, key: key, challenge: challenge, reply: false)) == nil)
        precondition((try? FormatChannel.seal("\n ", key: key, challenge: challenge, reply: false)) == nil)
        precondition((try? FormatChannel.open(body, key: key, challenge: challenge, reply: true)) == nil)
        precondition((try? FormatChannel.open(body, key: key, challenge: Data(repeating: 1, count: 32), reply: false)) == nil)
        precondition((try? FormatChannel.seal(String(repeating: "e", count: 16_385), key: key, challenge: challenge, reply: false)) == nil)
        var requests = 0
        let server = AutomationServer()
        server.configure { value in requests += 1; return value.uppercased() }
        precondition(!server.enabled && server.port == nil)
        try server.listen(key: key, port: .any)
        defer { server.disable() }
        for _ in 0..<100 where server.port == nil { try await Task.sleep(for: .milliseconds(20)) }
        guard let port = server.port else { throw ChannelError.disconnected }
        let echoed = try await FormatChannel.format("Hello, world.", key: key, port: port)
        precondition(echoed == "HELLO, WORLD." && requests == 1)
        let limit = String(repeating: "é", count: 8_192)
        let full = try await FormatChannel.format(limit, key: key, port: port)
        precondition(full == limit.uppercased() && requests == 2)
        let rejected = try? await FormatChannel.format("Never called", key: SymmetricKey(size: .bits256), port: port)
        precondition(rejected == nil && requests == 2)
        var rate = FormatRate()
        let now = ContinuousClock.now
        for _ in 0..<30 { precondition(rate.allow(at: now)) }
        precondition(!rate.allow(at: now))
        precondition(rate.allow(at: now.advanced(by: .seconds(61))))
        server.disable()
        precondition(!server.enabled && server.port == nil)
        print("Local API authenticated loopback, wrong key, tampering, replay, limit and shutdown passed")
    }
}
