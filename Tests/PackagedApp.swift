import AppKit
@main struct LaunchCheck {
    // Inspect only roles and labels. Never read field values or search result rows.
    private static func find(_ element: Element, role: String, label: String? = nil,
                             includeScroll: Bool = false, depth: Int = 0) -> Element? {
        guard depth < 12 else { return nil }
        let current = element.read(kAXRoleAttribute) as? String
        if current == role {
            guard let label else { return element }
            if element.read(kAXTitleAttribute) as? String == label ||
                element.read(kAXDescriptionAttribute) as? String == label { return element }
        }
        if current == kAXScrollAreaRole && !includeScroll { return nil }
        for child in (element.read(kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(100) {
            if let match = find(Element(ref: child), role: role, label: label,
                                includeScroll: includeScroll, depth: depth + 1) { return match }
        }
        return nil
    }

    private static func press(_ button: Element) throws {
        guard AXUIElementPerformAction(button.ref, kAXPressAction as CFString) == .success else {
            throw DeliveryFailure.unsupported
        }
    }

    @MainActor static func main() async throws {
        guard AXIsProcessTrusted() else { exit(2) }
        let app = Process()
        app.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
        try app.run()
        defer { if app.isRunning { app.terminate() } }
        let element = Element(ref: AXUIElementCreateApplication(app.processIdentifier))
        func waitFor(_ stage: String, attempts: Int = 40, _ check: (Element) -> Element?) async throws -> Element {
            for _ in 0..<attempts {
                try await Task.sleep(for: .milliseconds(100))
                if !app.isRunning { exit(4) }
                if let window = element.child(kAXFocusedWindowAttribute), let control = check(window) { return control }
            }
            print("Timed out waiting for " + stage)
            throw DeliveryFailure.changed
        }

        let search = try await waitFor("Home and sidebar Search", attempts: 120) { window in
            guard find(window, role: kAXButtonRole, label: "Start dictation", includeScroll: true) != nil else { return nil }
            return find(window, role: kAXButtonRole, label: "Search Just Say It")
        }
        print("Packaged app launched with Home and Start dictation accessible")
        try press(search)
        let close = try await waitFor("Search sheet with a query field and Close button") { window in
            guard let sheet = find(window, role: kAXSheetRole),
                  find(sheet, role: kAXTextFieldRole) != nil else { return nil }
            return find(sheet, role: kAXButtonRole, label: "Close")
        }
        try press(close)
        let dictionary = try await waitFor("Search dismissal and Dictionary sidebar button") { window in
            guard find(window, role: kAXSheetRole) == nil else { return nil }
            return find(window, role: kAXButtonRole, label: "Dictionary")
        }
        print("Sidebar Search opened with a text field and dismissed using Close")
        try press(dictionary)
        _ = try await waitFor("Dictionary Add word control") { window in
            find(window, role: kAXButtonRole, label: "Add word")
        }
        print("Sidebar navigation to Dictionary and its Add word control passed")
    }
}
