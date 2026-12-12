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
    static let shared = Session(voice: VoiceEngine())
    let voice: VoiceEngine
    init(voice: VoiceEngine) { self.voice = voice }
    @Published var page: Page? = .home
    @Published var latest: Entry? {
        didSet {
            if latest?.id != oldValue?.id || latest?.text != oldValue?.text { clearReceipt() }
            if latest?.id != oldValue?.id { notePeaks = []; noteSeconds = nil }
        }
    }
    @Published private(set) var canRetake = false
    @Published private(set) var previous = ""
    @Published private(set) var activeMode = ""
    @Published private(set) var capturingSince: Date?
    @Published private(set) var isRetaking = false
    @Published var showFinder = false
    @Published var showGuide = false
    @Published private(set) var noteSeconds: Double?
    @Published private(set) var notePeaks = [Double]()
    @Published private(set) var filePreview = ""
    @Published private(set) var readingFile = false
    private var pendingFile: UUID?
    private var statusClear: Task<Void, Never>?
    private var receipt: InsertionReceipt?
    private var expireReceipt: Task<Void, Never>?
    private var phaseWatch: AnyObject?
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

    private func clearReceipt() {
        receipt = nil
        canRetake = false
        expireReceipt?.cancel()
    }
    private func keepReceipt(_ new: InsertionReceipt) {
        clearReceipt()
        receipt = new
        canRetake = true
        expireReceipt = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(120)) } catch { return }
            self?.clearReceipt()
        }
    }

    func setUp() {
        guard panel == nil else { return }
        panel = CapsulePanel(session: self)
        AutomationServer.shared.configure { WritingDesk.shared.format($0, bundle: nil) }
        Shortcuts.shared.handler = { [weak self] action, down in self?.handle(action, down: down) }
        bind(Chord(rawValue: UserDefaults.standard.string(forKey: "chord") ?? "") ?? .control)
        voice.onFinal = { [weak self] text in self?.finish(text) }
        voice.onError = { [weak self] error in self?.failed(error) }
        phaseWatch = voice.$phase.sink { [weak self] phase in
            if phase == .listening { self?.capturingSince = .now }
        }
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

    func start(_ trigger: Action = .toggle, outside: Bool = false, expectedPID: pid_t? = nil) {
        guard !busy else { return }
        message = ""
        expiry?.cancel()
        panel?.orderOut(nil)
        do {
            target = outside ? try Destination.capture(expectedPID: expectedPID) : nil
            if target == nil && (trigger == .command || trigger == .rewrite) { throw DeliveryFailure.unsupported }
            if trigger == .retake {
                guard target != nil, let receipt, let latest, latest.outcome == .delivered else { throw DeliveryFailure.changed }
                try receipt.validate()
            }
            guard CaptureLock.acquire() else { throw VoiceFailure.busy }
        } catch {
            target = nil
            let note = trigger == .retake && (error as? DeliveryFailure) == .changed
                ? "Retake needs your last insertion and its original cursor position. You can still edit the text on Home."
                : error.localizedDescription
            announce(note, warning: true, floating: outside)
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
        isRetaking = trigger == .retake
        let mode = target.flatMap { rules.routes[$0.bundle] } ?? rules.mode
        activeMode = trigger == .command ? "Command" : isRetaking ? "Retake" : rules.literal ? "Verbatim" : mode.name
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
                    let next = try target.dictate(entry.text, spacing: false)
                    update.outcome = .delivered
                    self.keepReceipt(next)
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
                    self?.review(result, original: before) { try target.insert(result, replacing: before) }
                } catch { if !Task.isCancelled { self?.failed(error.localizedDescription) } }
            }
        } else {
            voice.start(handsFree: trigger == .handsFree, vocabulary: WritingDesk.shared.hints, settings: settings)
        }
    }

    func importNote(_ url: URL) {
        guard !busy, CaptureLock.acquire() else { announce("Finish the current recording first.", warning: true); return }
        let id = UUID()
        pendingFile = id
        page = .home
        readingFile = true
        busy = true
        message = ""
        targetName = "Voice note"
        settings = VoiceSettings()
        rules = WritingDesk.shared.rules
        let hints = WritingDesk.shared.hints
        let selectedSettings = settings
        work = Task {
            do {
                let result = try await VoiceNote.read(url, settings: selectedSettings, hints: hints) { [weak self] text in
                    Task { @MainActor in
                        guard let self, self.pendingFile == id else { return }
                        self.filePreview = String(text.suffix(900))
                    }
                }
                guard pendingFile == id, !Task.isCancelled else { return }
                finish(result.raw)
                if latest?.raw == result.raw {
                    notePeaks = result.peaks
                    noteSeconds = result.seconds
                }
            } catch {
                guard pendingFile == id, !Task.isCancelled else { return }
                reset()
                announce((error as? NoteFailure)?.localizedDescription ?? (error as? VoiceFailure)?.localizedDescription ??
                         "Couldn’t read this file. Choose a local voice note.", warning: true)
            }
        }
    }

    func cancel() {
        guard busy else { return }
        voice.cancel()
        reset()
    }

    private func reset() {
        work?.cancel()
        pendingFile = nil
        filePreview = ""
        readingFile = false
        work = nil
        expiry?.cancel()
        panel?.orderOut(nil)
        edit = nil
        previous = ""
        isRetaking = false
        capturingSince = nil
        pending = false
        preview = ""
        target = nil
        action = nil
        rules = WritingRules()
        if busy { CaptureLock.release() }
        busy = false
        _ = Shortcuts.shared.temporary(.confirm, enabled: false)
        _ = Shortcuts.shared.temporary(.cancel, enabled: false)
    }

    private func failed(_ reason: String) {
        let floating = external
        if action != .command && action != .retry && action != .rewrite && action != .retake && !voice.partial.isEmpty {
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
        // A retake may expire during capture or review. Never treat it as a fresh insertion.
        if action == .retake {
            guard let receipt, let first = latest, first.outcome == .delivered else {
                item.outcome = .held
                latest = item
                failed("Retake expired. The new wording is on Home.")
                return
            }
            guard first.text != text else { failed("Same wording. The original is unchanged."); return }
            review(text, original: first.text) { [weak self] in
                guard let self else { throw DeliveryFailure.changed }
                do {
                    guard self.receipt === receipt, self.latest == first else { throw DeliveryFailure.changed }
                    let next = try receipt.replace(with: text)
                    item.outcome = .delivered
                    self.latest = item
                    self.keepReceipt(next)
                } catch {
                    item.outcome = (error as? DeliveryFailure) == .uncertain ? .uncertain : .held
                    self.latest = item
                    throw error
                }
                if self.keepDays != 0 { try LocalStore.shared.save(item); self.libraryRevision += 1 }
            }
            return
        }
        let floating = external
        var next: InsertionReceipt?
        var issue = ""
        recovery = nil
        if let target {
            do {
                let style = rules.routes[target.bundle] ?? rules.mode
                let spacing = UserDefaults.standard.bool(forKey: "edgeSpacing") && !rules.literal &&
                    style != .verbatim && style != .developer && VoiceCommand.parse(raw) == nil
                next = try target.dictate(text, spacing: spacing)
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
        if let next { keepReceipt(next) }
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
            review(result.isEmpty ? "Delete the selected text?" : result, original: original) { try target.insert(result, replacing: original) }
        }
    }

    private func review(_ text: String, original: String = "", perform: @escaping () throws -> Void) {
        guard Shortcuts.shared.temporary(.confirm, enabled: true) else {
            failed("The confirm shortcut is in use. Choose another shortcut in Settings.")
            return
        }
        previous = original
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
        do { try edit(); reset() }
        catch {
            let floating = external
            reset()
            announce(error.localizedDescription, warning: true, floating: floating)
        }
    }
    func announce(_ note: String, warning: Bool = false, floating: Bool = false) {
        statusClear?.cancel()
        self.warning = warning
        message = note
        if !warning {
            statusClear = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                if self?.message == note { self?.message = "" }
            }
        }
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
