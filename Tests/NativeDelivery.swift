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
        let app = Element(ref: AXUIElementCreateApplication(pid))
        guard let field = app.child(kAXFocusedUIElementAttribute) else { throw DeliveryFailure.changed }
        var r = CFRange(location: 6, length: 4)
        let reset = AXValueCreate(.cfRange, &r)!
        guard AXUIElementSetAttributeValue(field.ref, kAXSelectedTextRangeAttribute as CFString, reset) == .success
        else { throw DeliveryFailure.selection }
        let guarded = try Destination.capture(expectedPID: pid)
        do {
            try guarded.insert("unwanted")
            throw DeliveryFailure.uncertain
        } catch DeliveryFailure.changed {}
        let target = try Destination.capture(expectedPID: pid)
        let before = try target.selected()
        guard before == "beta" else { throw DeliveryFailure.selection }
        var result = "gamma"
        if CommandLine.arguments.count > 2 {
            let path = URL(fileURLWithPath: CommandLine.arguments[2])
            let raw = try await VoiceFile.transcribe(path).map(\.text).joined()
            result = WritingRules().format(raw, bundle: target.bundle)
            precondition(result.lowercased().contains("bristol"))
        }
        try target.insert(result, replacing: before)
        do {
            try target.insert("gamma")
            throw DeliveryFailure.uncertain
        } catch DeliveryFailure.changed {}
        for _ in 0..<50 {
            if app.child(kAXFocusedUIElementAttribute)?.read(kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        // The fixture only enters its secure field after the exact replacement.
        do {
            _ = try Destination.capture(expectedPID: pid)
            throw DeliveryFailure.uncertain
        } catch DeliveryFailure.blocked {}
        precondition(clipboard == NSPasteboard.general.changeCount)
        print("Native selection replacement, duplicate refusal, secure field exclusion and unchanged pasteboard passed")
    }
}
