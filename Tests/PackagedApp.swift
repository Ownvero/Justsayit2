import AppKit
@main struct LaunchCheck {
    @MainActor static func main() async throws {
        guard AXIsProcessTrusted() else { exit(2) }
        let app = Process()
        app.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
        try app.run()
        defer { if app.isRunning { app.terminate() } }
        let element = Element(ref: AXUIElementCreateApplication(app.processIdentifier))
        for _ in 0..<120 {
            try await Task.sleep(for: .milliseconds(100))
            if !app.isRunning { exit(4) }
            if let window = element.child(kAXFocusedWindowAttribute) {
                func button(_ e:Element, _ title: String, _ depth:Int = 0) -> Element? {
                    guard depth < 10 else { return nil }
                    if e.read(kAXRoleAttribute) as? String == "AXButton",
                       e.read(kAXTitleAttribute) as? String == title || e.read(kAXDescriptionAttribute) as? String == title { return e }
                    for child in (e.read(kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(100) {
                        if let result = button(Element(ref:child), title, depth+1) { return result }
                    }
                    return nil
                }
                guard button(window,"Start dictation") != nil, let dictionary = button(window,"Dictionary") else { continue }
                print("Packaged app launched with Home and Start dictation accessible")
                guard AXUIElementPerformAction(dictionary.ref, kAXPressAction as CFString) == .success else { throw DeliveryFailure.unsupported }
                try await Task.sleep(for:.milliseconds(600))
                if button(window,"Add word") != nil { print("Sidebar navigation to Dictionary and its Add word control passed"); return }
                throw DeliveryFailure.unsupported
            }
        }
        throw DeliveryFailure.changed
    }
}
