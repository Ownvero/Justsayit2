import AppKit
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case home = "Home", history = "History", dictionary = "Dictionary", modes = "Modes"
    case snippets = "Snippets", meetings = "Meetings", models = "Models", settings = "Settings"
    var id: Self { self }
    var icon: String {
        switch self {
        case .home: "waveform"
        case .history: "clock.arrow.circlepath"
        case .dictionary: "character.book.closed"
        case .modes: "slider.horizontal.3"
        case .snippets: "text.quote"
        case .meetings: "person.2"
        case .models: "cpu"
        case .settings: "gearshape"
        }
    }
}

@MainActor final class Session: ObservableObject {
    static let shared = Session()
    let voice = VoiceEngine()
    @Published var page: Page? = .home
    @Published var latest: Entry?
    @Published var message = ""
    @Published var warning = false
    @Published var preview = ""
    @Published var pending = false
    @Published var chord: Chord = .control
    @Published var conflicts: [Action] = []
    @Published var libraryRevision = 0
    @Published var busy = false
    @Published var levels = [Double]()
    @Published var targetName = ""
    private var work: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var target: Destination?
    private var recovery: Recovery?
    private var settings = VoiceSettings()
    private var rules = WritingRules()
    private var action: Action?
    private var edit: (() throws -> Void)?
    private var panel: CapsulePanel?
    private var levelWatch: AnyObject?
    private var statusTask: Task<Void, Never>?
    var keepDays: Int { UserDefaults.standard.integer(forKey: "keepDays") }
    var external: Bool { target != nil }

    func setUp() {
        guard panel == nil else { return }
        panel = CapsulePanel(session: self)
        AutomationServer.shared.configure { WritingDesk.shared.format($0, bundle: nil) }
        Shortcuts.shared.handler = { [weak self] action, down in self?.handle(action, down: down) }
        bind(Chord(rawValue: UserDefaults.standard.string(forKey: "chord") ?? "") ?? .control)
        voice.onFinal = { [weak self] text in self?.finish(text) }
        voice.onError = { [weak self] error in self?.failed(error) }
        levelWatch = voice.$level.sink { [weak self] level in
            guard let self, self.voice.phase == .listening else { return }
            self.levels = Array((self.levels + [level]).suffix(27))
        }
        expireHistory()
        statusTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3600))
                self?.expireHistory()
            }
        }
    }

    func bind(_ chord: Chord) {
        guard !busy else { return }
        self.chord = chord
        UserDefaults.standard.set(chord.rawValue, forKey: "chord")
        conflicts = Shortcuts.shared.register(chord)
    }

    func expireHistory() {
        guard keepDays > 0 else { return }
        do {
            let cutoff = Date.now.addingTimeInterval(-86400 * Double(keepDays))
            try LocalStore.shared.purge(before: cutoff)
            if let latest, latest.date < cutoff { self.latest = nil }
            libraryRevision += 1
        } catch { announce(error.localizedDescription, warning: true) }
    }

    func handle(_ pressed: Action, down: Bool) {
        if !down {
            if pressed == .hold && action == .hold { voice.stop() }
            return
        }
        if pressed == .cancel { cancel(); return }
        if pressed == .confirm { apply(); return }
        if busy {
            if pressed == action && action != .hold { voice.stop() }
            return
        }
        let outside = NSWorkspace.shared.frontmostApplication?.processIdentifier != getpid()
        start(pressed, outside: outside)
    }

    func start(_ trigger: Action = .toggle, outside: Bool = false) {
        guard !busy else { return }
        message = ""
        expiry?.cancel()
        panel?.orderOut(nil)
        do {
            target = outside ? try Destination.capture() : nil
            if target == nil && (trigger == .command || trigger == .rewrite) { throw DeliveryFailure.unsupported }
            guard CaptureLock.acquire() else { throw VoiceFailure.busy }
        } catch {
            target = nil
            announce(error.localizedDescription, warning: true, floating: outside)
            return
        }
        busy = true
        action = trigger
        targetName = target?.name ?? "Just Say It"
        preview = ""
        levels = []
        guard Shortcuts.shared.temporary(.cancel, enabled: true) else {
            reset()
            announce("Escape is in use. Close the conflicting shortcut before recording.", warning: true, floating: outside)
            return
        }
        settings = VoiceSettings()
        rules = WritingDesk.shared.rules
        if outside { panel?.present() } else { page = .home }
        if trigger == .retry {
            guard let target, let entry = latest, entry.outcome == .held,
                  recovery?.id == entry.id, recovery?.bundle == target.bundle, target.range.length == 0 else {
                reset()
                announce("Place the cursor in the original app to retry a held dictation.", warning: true, floating: outside)
                return
            }
            review(entry.text) { [weak self] in
                guard let self, self.latest == entry,
                      self.recovery?.take(id: entry.id, bundle: target.bundle, selectionLength: target.range.length) == true
                else { throw DeliveryFailure.changed }
                var update = entry
                do {
                    try target.insert(entry.text)
                    update.outcome = .delivered
                } catch {
                    update.outcome = .uncertain
                    self.latest = update
                    throw error
                }
                self.latest = update
                if self.keepDays != 0 {
                    try LocalStore.shared.save(update)
                    self.libraryRevision += 1
                }
            }
        } else if trigger == .rewrite, let target {
            work = Task { [weak self] in
                do {
                    let before = try target.selected()
                    let prefs = UserDefaults.standard
                    let mode = Rewrite(rawValue: prefs.string(forKey: "rewrite") ?? "") ?? .shorten
                    let result = try await mode.apply(before, language: VoiceSettings().localeCode,
                        target: prefs.string(forKey: "translation") ?? "fr", instruction: prefs.string(forKey: "direction") ?? "")
                    try Task.checkCancellation()
                    guard result != before, !result.isEmpty else {
                        self?.failed("The selection is unchanged.")
                        return
                    }
                    self?.review(result) { try target.insert(result, replacing: before) }
                } catch { if !Task.isCancelled { self?.failed(error.localizedDescription) } }
            }
        } else {
            voice.start(handsFree: trigger == .handsFree, vocabulary: WritingDesk.shared.hints, settings: settings)
        }
    }

    func cancel() {
        guard busy else { return }
        voice.cancel()
        reset()
    }

    private func reset() {
        work?.cancel()
        work = nil
        expiry?.cancel()
        panel?.orderOut(nil)
        edit = nil
        pending = false
        preview = ""
        target = nil
        action = nil
        if busy { CaptureLock.release() }
        busy = false
        _ = Shortcuts.shared.temporary(.confirm, enabled: false)
        _ = Shortcuts.shared.temporary(.cancel, enabled: false)
    }

    private func failed(_ reason: String) {
        let floating = external
        if action != .command && action != .retry && action != .rewrite && !voice.partial.isEmpty {
            latest = Entry(raw: voice.partial, text: voice.partial, app: targetName, outcome: .held)
        }
        reset()
        announce(reason, warning: true, floating: floating)
    }

    private func finish(_ raw: String) {
        if action == .command, let target {
            do { try command(raw, target: target) }
            catch { failed(error.localizedDescription) }
            return
        }
        let text = rules.format(raw, bundle: target?.bundle, english: settings.localeCode.lowercased().hasPrefix("en"))
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            failed("Formatting left no words. Try verbatim mode.")
            latest = Entry(raw: raw, text: raw, app: targetName, outcome: .held)
            return
        }
        var item = Entry(raw: raw, text: text, app: targetName, outcome: .local)
        let floating = external
        var issue = ""
        recovery = nil
        if let target {
            do {
                try target.insert(text)
                item.outcome = .delivered
            } catch {
                item.outcome = (error as? DeliveryFailure) == .uncertain ? .uncertain : .held
                if item.outcome == .held {
                    recovery = Recovery(id: item.id, bundle: target.bundle)
                    issue = "Text held on Home. Place the cursor in " + target.name +
                        " and press " + chord.rawValue + "I to review before retrying."
                } else {
                    issue = error.localizedDescription + " Find the text on Home."
                }
            }
        }
        latest = item
        if keepDays != 0 {
            do { try LocalStore.shared.save(item); libraryRevision += 1 }
            catch { issue += " History couldn’t be saved. Your text is on Home." }
        }
        reset()
        if !issue.isEmpty { announce(issue, warning: true, floating: floating) }
    }

    private func command(_ raw: String, target: Destination) throws {
        guard let command = VoiceCommand.parse(raw) else {
            failed("Unknown command. See Settings for the supported phrases.")
            return
        }
        switch command {
        case .undo, .redo:
            review(command == .redo ? "Redo last edit" : "Undo last edit") { try target.editMenu(redo: command == .redo) }
        case .moveLeft, .moveRight, .startOfLine, .endOfLine:
            if command == .moveLeft || command == .moveRight { try target.move(right: command == .moveRight) }
            else { try target.line(end: command == .endOfLine) }
            reset()
        case .snippet(let name):
            guard let text = WritingDesk.shared.snippet(name) else { failed("No matching snippet."); return }
            let before = target.range.length == 0 ? nil : try target.selected()
            review(text) { try target.insert(text, replacing: before) }
        default:
            let original = try target.selected()
            let result: String
            switch command {
            case .deleteSelection: result = ""
            case .uppercase: result = original.uppercased()
            case .lowercase: result = original.lowercased()
            case .replaceSelection(let text): result = text
            default: return
            }
            review(result.isEmpty ? "Delete the selected text?" : result) { try target.insert(result, replacing: original) }
        }
    }

    private func review(_ text: String, perform: @escaping () throws -> Void) {
        guard Shortcuts.shared.temporary(.confirm, enabled: true) else {
            failed("The confirm shortcut is in use. Choose another shortcut in Settings.")
            return
        }
        preview = text
        pending = true
        edit = perform
        panel?.present(expanded: true)
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            self?.cancel()
        }
    }
    func apply() {
        guard pending, let edit else { return }
        do { try edit(); reset() } catch { failed(error.localizedDescription) }
    }
    func announce(_ note: String, warning: Bool = false, floating: Bool = false) {
        self.warning = warning
        message = note
        if floating && !busy {
            panel?.present(expanded: true)
            expiry?.cancel()
            expiry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                self?.panel?.orderOut(nil)
            }
        }
    }
    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(text, forType: .string) { announce("Copied") }
        else { announce("Couldn’t copy the text.", warning: true) }
    }
}
