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
                session.showFinder = true
                try await Task.sleep(for: .milliseconds(600))
                guard let sheet = window.attachedSheet?.contentView else { exit(6) }
                let search = sheet.bitmapImageRepForCachingDisplay(in: sheet.bounds)!
                sheet.cacheDisplay(in: sheet.bounds, to: search)
                try search.representation(using: .png, properties: [:])!.write(
                    to: URL(fileURLWithPath: folder).appendingPathComponent("Search.png"))
                // Drive only the preview app's own field editor and sheet.
                guard let searchWindow = window.attachedSheet,
                      let editor = searchWindow.firstResponder as? NSTextView else { exit(7) }
                editor.insertText("dictionary", replacementRange: editor.selectedRange())
                try await Task.sleep(for: .milliseconds(400))
                guard let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: searchWindow.windowNumber,
                    context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false,
                    keyCode: 36) else { exit(8) }
                searchWindow.sendEvent(enter)
                try await Task.sleep(for: .milliseconds(500))
                guard session.page == .dictionary, !session.showFinder else { exit(9) }
                print("Search field focus, typed query and Return navigation passed")
                session.page = .home
                if let file = ProcessInfo.processInfo.environment["JSI_SYNTHETIC"] {
                    session.importNote(URL(fileURLWithPath: file))
                    for _ in 0..<300 where session.readingFile { try await Task.sleep(for: .milliseconds(100)) }
                    guard session.latest?.text.lowercased().contains("bristol") == true else { exit(5) }
                    try await Task.sleep(for: .milliseconds(400))
                    let root = window.contentView!
                    let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
                    root.cacheDisplay(in: root.bounds, to: bitmap)
                    let path = URL(fileURLWithPath: folder).appendingPathComponent("VoiceNote.png")
                    try bitmap.representation(using: .png, properties: [:])!.write(to: path)
                }
                exit(0)
            } catch { exit(4) }
        }
    }
}
