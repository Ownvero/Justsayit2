import AppKit
@main struct NativeDelivery {
    @MainActor static func main() async throws {
        guard AXIsProcessTrusted() else { print("Missing Accessibility access"); exit(2) }
        let fixture = Process()
        fixture.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
        try fixture.run()
        defer { if fixture.isRunning { fixture.terminate() } }
        let pid = fixture.processIdentifier
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(50))
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { break }
        }
        try await Task.sleep(for: .milliseconds(300))
        let clipboard = NSPasteboard.general.changeCount
        let stale = try Destination.capture(expectedPID: pid)
        try Destination.capture(expectedPID: pid).move(right: true)
        do {
            try stale.insert("unwanted")
            throw DeliveryFailure.uncertain
        } catch DeliveryFailure.changed {}
        try await Task.sleep(for: .milliseconds(200))
        let target = try Destination.capture(expectedPID: pid)
        let before = try target.selected()
        guard before == "beta" else { throw DeliveryFailure.selection }
        try target.insert("gamma", replacing: before)
        do {
            try target.insert("gamma")
            throw DeliveryFailure.uncertain
        } catch DeliveryFailure.changed {}
        try await Task.sleep(for: .milliseconds(400))
        // The fixture only enters its secure field after the exact replacement.
        do {
            _ = try Destination.capture(expectedPID: pid)
            throw DeliveryFailure.uncertain
        } catch DeliveryFailure.blocked {}
        precondition(clipboard == NSPasteboard.general.changeCount)
        print("Native selection replacement, duplicate refusal, secure field exclusion and unchanged pasteboard passed")
    }
}
