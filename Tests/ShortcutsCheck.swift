import AppKit
@main struct ShortcutsCheck {
    @MainActor static func main() {
        _ = NSApplication.shared
        let keys = Shortcuts.shared
        let collisions = keys.register(.control)
        let escape = keys.temporary(.cancel, enabled: true)
        let apply = keys.temporary(.confirm, enabled: true)
        _ = keys.temporary(.cancel, enabled: false)
        _ = keys.temporary(.confirm, enabled: false)
        guard collisions.isEmpty && escape && apply else {
            print("Unavailable shortcuts", collisions.map(\.title), "Escape", escape, "Apply", apply)
            exit(1)
        }
        print("Default shortcuts, Escape and confirmation registered on this Mac")
    }
}
