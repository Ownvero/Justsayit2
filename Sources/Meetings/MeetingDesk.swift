import AppKit
import AVFoundation
import Combine

@MainActor final class MeetingDesk: NSObject, ObservableObject {
    static let shared = MeetingDesk(store: .shared)
    @Published private(set) var notes = [MeetingNote]()
    @Published private(set) var isRecording = false
    @Published private(set) var stopping = false
    @Published private(set) var progress = ""
    @Published private(set) var preview = ""
    @Published private(set) var playing: UUID?
    struct Focus: Identifiable {
        let id = UUID()
        let lineID: UUID?
        let itemID: UUID?
        let query: String
    }
    @Published private(set) var focus: Focus?
    @Published var selected: UUID? {
        didSet { if selected != oldValue { focus = nil } }
    }
    @Published var error: String?
    @Published private var job: Task<Void, Never>?
    private let library: MeetingLibrary
    private var capture: MeetingCapture?
    private var startTask: Task<Void, Never>?
    private var playback: (id: UUID, engine: AVAudioEngine, file: AVAudioFile)?
    private var processingToken: UUID?
    private var sleepObserver: NSObjectProtocol?
    private var paused = false

    var busy: Bool { isRecording || job != nil }
    var current: MeetingNote? { notes.first { $0.id == selected } }

    init(store: LocalStore) {
        library = .init(store: store)
        super.init()
        do { notes = try library.open() } catch { report(error) }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.interrupt(MeetingFailure.interrupted) }
        }
    }

    deinit {
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
    }

    func report(_ problem: Error) {
        switch problem {
        case is CancellationError: break
        case is VoiceFailure, is MeetingFailure, is StorageFailure: error = problem.localizedDescription
        default: error = "Check that the media is readable and this Mac has enough free space. Try again."
        }
    }

    private func persist(_ note: MeetingNote) throws {
        try library.save(note)
        if let index = notes.firstIndex(where: { $0.id == note.id }) { notes[index] = note }
        else { notes.insert(note, at: 0) }
    }

    @discardableResult func open(_ id: UUID, matching query: String = "") -> Bool {
        guard !busy, let note = notes.first(where: { $0.id == id }) else { return false }
        stopPlaying()
        selected = id
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let line = term.isEmpty ? nil : note.lines.first { $0.matches(term) }
        let item = term.isEmpty || line != nil ? nil : note.items.first { $0.matches(term) }
        focus = Focus(lineID: line?.id, itemID: item?.id, query: line == nil ? "" : term)
        return true
    }

    func update(_ id: UUID, _ change: (inout MeetingNote) throws -> Void) throws {
        guard !busy, var note = current, note.id == id else { throw MeetingFailure.busy }
        try change(&note)
        try persist(note)
    }

    func remove(_ id: UUID) throws {
        guard !busy else { throw MeetingFailure.busy }
        stopPlaying()
        try library.remove(id)
        notes.removeAll { $0.id == id }
        if selected == id { selected = nil }
    }

    func eraseAll() throws {
        guard !busy else { throw MeetingFailure.busy }
        stopPlaying()
        try library.eraseAll()
        notes.removeAll()
        selected = nil
        error = nil
    }

    func record(includeSystem: Bool, keep: Bool) {
        guard !busy, CaptureLock.acquire() else { report(MeetingFailure.busy); return }
        stopPlaying()
        error = nil
        paused = false
        let title = Date.now.formatted(date: .abbreviated, time: .shortened)
        let note = MeetingNote(title: title, keepAudio: keep, interrupted: true, localeCode: VoiceSettings().localeCode)
        do {
            try persist(note)
            let folder = try library.createFolder(for: note.id)
            selected = note.id
            let recorder = MeetingCapture(folder: folder) { [weak self] part in
                DispatchQueue.main.async { self?.receive(part, id: note.id) }
            } failed: { [weak self] problem in
                Task { @MainActor in
                    if self?.selected == note.id { self?.interrupt(problem) }
                }
            }
            capture = recorder
            isRecording = true
            progress = "Starting recording…"
            startTask = Task {
                do {
                    try await recorder.start(includeSystem: includeSystem)
                    if !stopping { progress = includeSystem ? "Recording microphone and Mac audio" : "Recording microphone" }
                } catch {
                    if !stopping {
                        interrupt(error is VoiceFailure || !includeSystem ? error : MeetingFailure.system)
                    }
                }
            }
        } catch {
            CaptureLock.release()
            try? remove(note.id)
            report(error)
        }
    }

    private func receive(_ part: MeetingPart, id: UUID) {
        guard var note = notes.first(where: { $0.id == id }) else { return }
        note.append(part)
        do { try persist(note) } catch { interrupt(error); return }
        if !paused { resume(id) }
    }

    private func interrupt(_ reason: Error) {
        guard isRecording && !stopping else { return }
        report(reason)
        finish(interrupted: true)
    }

    func stop() { finish(interrupted: false) }

    private func finish(interrupted: Bool) {
        guard let recorder = capture, !stopping, let id = selected else { return }
        stopping = true
        progress = "Finishing recording…"
        startTask?.cancel()
        Task {
            await startTask?.value
            await recorder.finish()
            startTask = nil
            capture = nil
            isRecording = false
            stopping = false
            CaptureLock.release()
            progress = job == nil ? "" : "Transcribing…"
            do {
                if var note = notes.first(where: { $0.id == id }) {
                    // Reconcile files already sealed on the serial writer queue even if
                    // a notification has yet to reach the main actor.
                    let files = try FileManager.default.contentsOfDirectory(at: library.folder(id), includingPropertiesForKeys: nil)
                    for url in files { if let part = MeetingPart.checkpoint(url) { note.append(part) } }
                    note.interrupted = interrupted
                    if note.processed.isEmpty && note.pending.isEmpty { try remove(id) }
                    else {
                        try persist(note)
                        if !paused { resume(id) }
                    }
                }
            } catch { report(error) }
        }
    }

    func addFiles(_ urls: [URL], keep: Bool) {
        guard !busy else { return }
        guard urls.count <= 50 else { report(MeetingFailure.tooLarge); return }
        stopPlaying()
        error = nil
        paused = false
        let locale = VoiceSettings().localeCode
        job = Task {
            defer { ended() }
            for (index, url) in urls.enumerated() {
                if Task.isCancelled { break }
                var note = MeetingNote(title: url.deletingPathExtension().lastPathComponent, keepAudio: keep,
                                       interrupted: true, localeCode: locale)
                progress = "Preparing file \(index+1) of \(urls.count)…"
                do {
                    try persist(note)
                    selected = note.id
                    let scope = url.startAccessingSecurityScopedResource()
                    defer { if scope { url.stopAccessingSecurityScopedResource() } }
                    let parts = try await library.importTrack(from: url, into: note.id)
                    for part in parts { note.append(part) }
                    note.interrupted = false
                    try persist(note)
                    progress = "Transcribing file \(index+1) of \(urls.count)…"
                    try await drain(note.id)
                } catch {
                    if note.pending.isEmpty {
                        do {
                            try library.remove(note.id)
                            notes.removeAll { $0.id == note.id }
                            if selected == note.id { selected = nil }
                        } catch { report(error) }
                    }
                    report(error)
                }
            }
        }
    }

    func resume(_ id: UUID, legacyLocale: String? = nil) {
        guard job == nil, var note = notes.first(where: { $0.id == id }), !note.pending.isEmpty else { return }
        if note.localeCode == nil {
            guard let legacyLocale else { report(VoiceFailure.missingLanguage); return }
            note.localeCode = legacyLocale
            do { try persist(note) } catch { report(error); return }
        }
        if !isRecording { progress = "Transcribing…"; error = nil }
        paused = false
        job = Task {
            defer { ended() }
            do { try await drain(id) }
            catch { paused = true; report(error) }
        }
    }

    func pause() {
        paused = true
        job?.cancel()
    }

    private func ended() {
        processingToken = nil
        preview = ""
        job = nil
        if !isRecording { progress = "" }
    }

    private func drain(_ id: UUID) async throws {
        guard let locale = notes.first(where: { $0.id == id })?.localeCode else { throw VoiceFailure.missingLanguage }
        let settings = VoiceSettings(localeCode: locale)
        while let part = notes.first(where: { $0.id == id })?.pending.first {
            try Task.checkCancellation()
            let url = try library.media(part, in: id)
            let token = UUID()
            processingToken = token
            let transcript = try await VoiceFile.transcribe(url, settings: settings) { [weak self] text in
                Task { @MainActor in
                    if self?.processingToken == token { self?.preview = String(text.suffix(280)) }
                }
            }
            processingToken = nil
            preview = ""
            try Task.checkCancellation()
            guard var note = notes.first(where: { $0.id == id }) else { return }
            note.complete(part, transcript: transcript)
            try persist(note)
            if !note.keepAudio { try FileManager.default.removeItem(at: url) }
        }
    }

    func play(_ line: MeetingLine) {
        guard !isRecording, let note = current else { return }
        let wasPlaying = playing == line.id
        stopPlaying()
        guard !wasPlaying else { return }
        do {
            let clip = try library.excerpt(line, in: note)
            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: clip.file.processingFormat)
            try engine.start()
            let token = UUID()
            playback = (token, engine, clip.file)
            playing = line.id
            // Schedule only the selected frames, independent of UI responsiveness.
            player.scheduleSegment(clip.file, startingFrame: clip.start, frameCount: clip.count, at: nil,
                                   completionCallbackType: .dataPlayedBack) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.playback?.id == token else { return }
                    self.stopPlaying()
                }
            }
            player.play()
        } catch { report(error) }
    }

    func stopPlaying() {
        playback?.engine.stop()
        playback = nil
        playing = nil
    }
}
