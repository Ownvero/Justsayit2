import AppKit

/// Disposable cross-process target. Only synthetic content. No clipboard writes.
@main struct Editor {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 180),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Just Say It · Delivery test"
        let editor = NSTextView(frame: NSRect(x: 12, y: 80, width: 396, height: 88))
        let secret = NSSecureTextField(frame: NSRect(x: 12, y: 20, width: 396, height: 24))
        window.contentView?.addSubview(editor)
        window.contentView?.addSubview(secret)
        editor.string = "Alpha beta"
        editor.setSelectedRange(NSRange(location: 6, length: 4))
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(editor)
        app.activate(ignoringOtherApps: true)
        Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { _ in exit(2) }
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { timer in
            MainActor.assumeIsolated {
                if editor.string == "Alpha beta" && editor.selectedRange().length == 0 {
                    editor.setSelectedRange(NSRange(location: 6, length: 4))
                }
                if editor.string == "Alpha gamma" {
                    window.makeFirstResponder(secret)
                    timer.invalidate()
                }
            }
        }
        app.run()
    }
}
