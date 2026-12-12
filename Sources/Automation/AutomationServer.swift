import CryptoKit
import Foundation
import Network
import SwiftUI

struct FormatRate {
    private var attempts = [ContinuousClock.Instant]()

    mutating func allow(at now: ContinuousClock.Instant = .now) -> Bool {
        attempts.removeAll { $0.duration(to: now) >= .seconds(60) }
        guard attempts.count < 30 else { return false }
        attempts.append(now)
        return true
    }
}

@MainActor final class AutomationServer: ObservableObject {
    static let shared = AutomationServer()
    @Published private(set) var enabled = false
    @Published private(set) var port: NWEndpoint.Port?
    @Published private(set) var message: String?
    private var listener: NWListener?
    private var peers: [ObjectIdentifier: NWConnection] = [:]
    private var rate = FormatRate()
    private var transform: ((String) -> String)?

    func configure(_ format: @escaping (String) -> String) {
        transform = format
    }

    func enable() {
        guard !enabled else { return }
        do { try listen(key: FormatCredentials.renew(), port: FormatChannel.port) }
        catch ChannelError.credential { message = "Unlock your login keychain and try again." }
        catch { message = "Local formatting could not start. Try again." }
    }

    func listen(key: SymmetricKey, port: NWEndpoint.Port) throws {
        guard !enabled, transform != nil else { throw ChannelError.invalid }
        let options = NWParameters.tcp
        options.requiredInterfaceType = .loopback
        options.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        let socket = try NWListener(using: options)
        socket.stateUpdateHandler = { [weak self, weak socket] state in
            MainActor.assumeIsolated {
                guard let self, let socket, self.listener === socket else { return }
                switch state {
                case .ready:
                    self.port = socket.port
                case .failed, .waiting:
                    self.disable()
                    self.message = "Local formatting could not bind to this Mac. Check for another running copy."
                default: break
                }
            }
        }
        socket.newConnectionHandler = { [weak self, weak socket] peer in
            MainActor.assumeIsolated {
                guard let self, let socket, self.listener === socket, self.peers.count < 4, self.rate.allow(),
                      case .hostPort(.ipv4(let host), _) = peer.endpoint, host == .loopback else {
                    peer.cancel()
                    return
                }
                self.peers[ObjectIdentifier(peer)] = peer
                peer.start(queue: .main)
                Task { await self.serve(peer, key: key) }
            }
        }
        listener = socket
        message = nil
        enabled = true
        socket.start(queue: .main)
    }

    private func serve(_ peer: NWConnection, key: SymmetricKey) async {
        let id = ObjectIdentifier(peer)
        let expiry = Task {
            try await Task.sleep(for: .seconds(5))
            peers.removeValue(forKey: id)
            peer.cancel()
        }
        defer {
            expiry.cancel()
            peers.removeValue(forKey: id)
            peer.cancel()
        }
        do {
            let challenge = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            try await FormatChannel.send(challenge, over: peer, framed: false)
            let packet = try await FormatChannel.receive(over: peer, reply: false)
            let text = try FormatChannel.open(packet, key: key, challenge: challenge, reply: false)
            guard peers[id] === peer, let transform else { return }
            let output = try FormatChannel.seal(transform(text), key: key, challenge: challenge, reply: true)
            try await FormatChannel.send(output, over: peer)
        } catch {
            // Close without disclosing whether framing, authentication or validation failed.
        }
    }

    func disable() {
        listener?.cancel()
        listener = nil
        for peer in peers.values { peer.cancel() }
        peers.removeAll()
        enabled = false
        port = nil
        message = nil
    }
}

struct APIControls: View {
    @ObservedObject private var server = AutomationServer.shared

    var body: some View {
        Toggle("Allow local formatting until quit", isOn: Binding(
            get: { server.enabled },
            set: { if $0 { server.enable() } else { server.disable() } }
        ))
        Text("The bundled jsi command can format text with your writing rules. Connections stay on this Mac and use a key in your login keychain.")
            .foregroundStyle(.secondary)
        if let port = server.port {
            LabeledContent("Listening on this Mac", value: "127.0.0.1:\(port.rawValue)")
            Text("Pipe text into Contents/Helpers/jsi format inside the app bundle.")
                .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
        } else if server.enabled {
            ProgressView("Starting local formatting…").controlSize(.small)
        } else if let message = server.message {
            Label(message, systemImage: "exclamationmark.triangle")
        }
    }
}
