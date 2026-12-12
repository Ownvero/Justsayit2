import AppKit

@main struct RetakeChecks {
    @MainActor static func main() async throws {
        guard AXIsProcessTrusted() else { print("Missing Accessibility access"); exit(2) }
        let fixture = Process()
        fixture.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
        try fixture.run()
        defer { if fixture.isRunning { fixture.terminate() } }
        let pid = fixture.processIdentifier
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(50))
            if (try? Destination.capture(expectedPID: pid).range) == NSRange(location: 6, length: 4) { break }
        }
        let app = Element(ref: AXUIElementCreateApplication(pid))
        guard let field = app.child(kAXFocusedUIElementAttribute) else { throw DeliveryFailure.changed }
        func capture() throws -> Destination { try Destination.capture(expectedPID: pid) }
        func expect(_ expected: String) throws {
            guard let value = field.read(kAXValueAttribute) as? String, value == expected else { throw DeliveryFailure.uncertain }
        }
        // Begin with the fixture's "beta" selected and place the cursor after it.
        try capture().move(right: true)
        let first = try capture().dictate("tomorrow", spacing: true)
        try expect("Alpha beta tomorrow")
        try first.validate()
        let second = try first.replace(with: "Monday")
        try expect("Alpha beta Monday")
        do { try first.validate(); fatalError("accepted a consumed receipt") }
        catch DeliveryFailure.changed {}
        try second.validate()
        try capture().move(right: false)
        do { try second.validate(); fatalError("followed the moving cursor") }
        catch DeliveryFailure.changed {}
        try capture().move(right: true)
        var r = CFRange(location: 11, length: 6)
        let reset = AXValueCreate(.cfRange, &r)!
        guard AXUIElementSetAttributeValue(field.ref, kAXSelectedTextRangeAttribute as CFString, reset) == .success else { throw DeliveryFailure.unsupported }
        try capture().insert("Friday", replacing: "Monday")
        do { _ = try second.replace(with: "Saturday"); fatalError("overwrote an equal-length manual edit") }
        catch DeliveryFailure.changed {}
        try expect("Alpha beta Friday")
        print("Native retake passed, including exact range, moving caret and equal-length manual edit safeguards")
    }
}
