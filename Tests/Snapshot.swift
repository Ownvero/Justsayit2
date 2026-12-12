import AppKit
import SwiftUI
import ScreenCaptureKit

/// Build-time only. A distinct bundle and temporary empty store keep user data out of captures.
enum Snapshot {
    @MainActor static func run(_ session: Session) {
        Task { @MainActor in
            do {
                guard let folder = ProcessInfo.processInfo.environment["JSI_SNAPSHOTS"] else { exit(2) }
                try await Task.sleep(for: .milliseconds(750))
                guard let window = NSApplication.shared.windows.first(where: { $0.title == "Just Say It 2" }) ?? NSApp.keyWindow else { exit(3) }
                window.setContentSize(.init(width: 976, height: 680))
                window.center()
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
                for page in Page.allCases + [.home] {
                    let dark = page == .home && session.page == .settings
                    UserDefaults.standard.set(dark ? "Dark" : "Light", forKey: "theme")
                    NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    session.page = page
                    try await Task.sleep(for: .milliseconds(500))
                    let root = window.contentView!
                    let rect = root.bounds
                    let bitmap = root.bitmapImageRepForCachingDisplay(in: rect)!
                    root.cacheDisplay(in: rect, to: bitmap)
                    let file = URL(fileURLWithPath: folder).appendingPathComponent(page.rawValue + (dark ? "-dark" : "") + ".png")
                    try bitmap.representation(using: .png, properties: [:])!.write(to: file)
                }
                exit(0)
            } catch { exit(4) }
        }
    }
}
