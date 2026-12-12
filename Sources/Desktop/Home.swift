import SwiftUI
import AVFoundation
import Speech
import UniformTypeIdentifiers

struct Home: View {
    @ObservedObject var session: Session
    @ObservedObject var voice: VoiceEngine
    @ObservedObject private var desk = WritingDesk.shared
    @AppStorage("voice.locale") private var locale = "en-GB"
    @AppStorage("keepDays") private var keepDays = 0
    @State private var available: Bool?
    @State private var compare: Entry?
    @State private var original = false
    @State private var dragging = false
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var permitted = AXIsProcessTrusted()
    @Environment(\.scenePhase) private var scene

    private var ready: Bool { available == true && microphone != .denied && microphone != .restricted }
    private var didBlock: Bool { microphone == .denied || microphone == .restricted }
    private var prompt: String {
        if session.readingFile { return "Transcribing file" }
        if available == false { return "Choose a language" }
        if didBlock { return "Allow microphone" }
        if session.pending { return "Review the edit" }
        if session.busy { return voice.phase.label }
        return "Start dictation"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                recorder
                if !session.busy {
                    if !permitted {
                        HStack(spacing: 16) {
                            Image(systemName: "cursorarrow.click.2").font(.title2)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Write directly in other apps").font(.headline)
                                Text("Allow Accessibility to insert at your cursor. You can already dictate here.")
                                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Button("Allow access…") { requestAccessibility() }
                        }
                    }
                    if let item = session.latest { result(item) }
                    else { firstSteps }
                } else { live }
                Divider()
                guide
            }.padding(.horizontal, 2).padding(.vertical, 8)
        }
        .overlay {
            if dragging {
                RoundedRectangle(cornerRadius: 16).fill(.regularMaterial)
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.voice, style: .init(lineWidth: 2, dash: [8])))
                    .overlay(Label("Drop a voice note to transcribe", systemImage: "waveform").font(.title2))
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { files, _ in
            guard files.count == 1, let file = files.first, file.isFileURL else { return false }
            session.importNote(file)
            return true
        } isTargeted: { dragging = $0 }
        .task(id: locale) {
            let installed = await SpeechTranscriber.installedLocales
            available = installed.contains { $0.identifier(.bcp47) == locale }
        }
        .onChange(of: scene) { refresh() }
        .onChange(of: session.busy) { refresh() }
        .onChange(of: session.latest?.id) { original = false }
        .onAppear { refresh() }
        .sheet(item: $compare) { item in EditorSheet(item: item, session: session) }
    }

    private var recorder: some View {
        VStack(spacing: 20) {
            HStack(spacing: 20) {
                Button(action: toggle) {
                    HStack(spacing: 20) {
                        ZStack {
                            Circle().fill(Color(red: 0.66, green: 0.94, blue: 0.83))
                            if session.busy && voice.phase != .listening {
                                ProgressView().controlSize(.small).tint(.black)
                            } else {
                                Image(systemName: session.busy ? "stop.fill" : available == false ? "globe" : "mic.fill")
                                    .font(.system(size: 29, weight: .medium)).foregroundStyle(Color(red: 0.03, green: 0.20, blue: 0.18))
                            }
                        }.frame(width: 68, height: 68)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(prompt).font(.system(size: 23, weight: .medium))
                            Text(recorderHint).font(.system(size: 13)).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
                        }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                .disabled(available == nil || (session.busy && voice.phase != .listening))
                .accessibilityLabel(voice.phase == .listening ? "Finish" : prompt)
                .keyboardShortcut(.return, modifiers: .command)
                Spacer(minLength: 4)
                if session.busy {
                    if let start = session.capturingSince, voice.phase == .listening {
                        Text(start, style: .timer).monospacedDigit().font(.title3).fixedSize()
                    }
                    Button("Cancel", systemImage: "xmark.circle", action: session.cancel)
                        .buttonStyle(.plain).labelsHidden().font(.title2)
                } else {
                    Button(action: choose) {
                        Label("Open audio…", systemImage: "waveform.badge.plus")
                            .font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 36)
                            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).disabled(available != true).help("Transcribe a local audio file up to five minutes long")
                }
            }
            Rectangle().fill(.white.opacity(0.17)).frame(height: 1)
            HStack(spacing: 16) {
                if session.busy {
                    Label(session.readingFile ? "Voice note" : session.activeMode, systemImage: "waveform")
                    if voice.phase == .listening { Meter(levels: session.levels).frame(width: 160, height: 26).environment(\.colorScheme, .dark) }
                    Spacer()
                    Text(session.targetName).lineLimit(1)
                } else {
                    Menu {
                        ForEach(WritingMode.allCases) { mode in
                            Button {
                                do { try desk.update { $0.mode = mode } }
                                catch { session.announce(error.localizedDescription, warning: true) }
                            } label: {
                                if desk.rules.mode == mode { Label(mode.name, systemImage: "checkmark") }
                                else { Text(mode.name) }
                            }
                        }
                    } label: {
                        Label(desk.modeName, systemImage: "slider.horizontal.3")
                    }.menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
                    .tint(.white).environment(\.colorScheme, .dark).disabled(desk.rules.literal || desk.locked)
                    .accessibilityLabel("Writing mode " + desk.modeName)
                    Spacer()
                    Button { session.page = .settings } label: {
                        Label(keepDays == 0 ? "History off" : (keepDays < 0 ? "History on" : "History · \(keepDays) days"),
                              systemImage: keepDays == 0 ? "clock.badge.xmark" : "clock")
                    }.buttonStyle(.plain)
                    Label("On device", systemImage: "lock")
                }
            }.font(.system(size: 13)).foregroundStyle(.white.opacity(0.88)).frame(height: 24)
        }.padding(24).foregroundStyle(.white)
            .background(Color(red: 0.046, green: 0.225, blue: 0.205), in: RoundedRectangle(cornerRadius: 18))
    }
    private var recorderHint: String {
        if session.readingFile { return "Audio stays on this Mac" }
        if available == false { return "Install an offline language to get started" }
        if didBlock { return "Check microphone access in System Settings" }
        if session.busy { return voice.phase == .listening ? "Press stop when you’re finished" : "Esc to cancel" }
        if microphone == .notDetermined { return "Allow microphone access when prompted" }
        return "Record here or drop in a short audio file"
    }

    private var firstSteps: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Write in another app").font(.system(size: 19, weight: .medium))
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Hold to speak").font(.headline)
                    Text("Put the cursor in a text field. Release to insert.").foregroundStyle(.secondary)
                }
                Spacer()
                shortcut(.hold)
            }
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Retake your last dictation").font(.headline)
                    Text("Keep the cursor in place, speak a new version and review it before replacing the original.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                shortcut(.retake)
            }
        }.padding(.vertical, 8)
    }

    private var live: some View {
        VStack(alignment: .leading, spacing: 12) {
            if session.pending {
                Text(session.preview).font(.title3).textSelection(.enabled)
            } else {
                let text = session.readingFile ? session.filePreview : voice.partial
                Text(text.isEmpty ? "Waiting for words…" : text)
                    .font(.system(size: 19)).lineSpacing(5).foregroundStyle(text.isEmpty ? .secondary : .primary)
            }
        }
    }

    private func result(_ item: Entry) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(item.outcome.rawValue).font(.system(size: 17, weight: .medium))
                if item.app != "Just Say It" { Text("· " + item.app).foregroundStyle(.secondary).lineLimit(1) }
                Spacer()
                if item.raw != item.text {
                    Picker("Text version", selection: $original) {
                        Text("Original").tag(true)
                        Text("Formatted").tag(false)
                    }.labelsHidden().fixedSize().pickerStyle(.segmented)
                }
            }
            if let seconds = session.noteSeconds, !session.notePeaks.isEmpty {
                HStack(spacing: 12) {
                    Meter(levels: session.notePeaks).frame(height: 36)
                        .accessibilityHidden(true)
                    Text(String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)).monospacedDigit()
                }
            }
            let value = original ? item.raw : item.text
            Text(verbatim: value).font(.system(size: 18)).lineSpacing(5).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 12) {
                Button("Copy", systemImage: "doc.on.doc") { session.copy(value) }.buttonStyle(.borderedProminent)
                Button("Edit and refine…") { compare = item }
                Spacer()
                Text("\(value.split(whereSeparator: \.isWhitespace).count) words").foregroundStyle(.secondary)
                Button("Clear", systemImage: "xmark.circle") { session.latest = nil }.buttonStyle(.plain)
            }
            if session.canRetake && !session.conflicts.contains(.retake) {
                HStack { Text("Retake at the same cursor").foregroundStyle(.secondary); Spacer(); shortcut(.retake) }
            }
        }
    }

    @ViewBuilder private func shortcut(_ action: Action) -> some View {
        if session.conflicts.contains(action) {
            Button("Change shortcut…") { session.page = .settings }
        } else { Keys(chord: session.chord, action: action) }
    }
    private var guide: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { session.showGuide.toggle() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "keyboard")
                        Text("Shortcut guide").fontWeight(.medium)
                        Image(systemName: session.showGuide ? "chevron.up" : "chevron.down").font(.caption)
                    }
                }.buttonStyle(.plain)
                Spacer()
                Button("Customise…") { session.page = .settings }.buttonStyle(.plain).foregroundStyle(Color.voice)
            }
            if session.showGuide {
                ForEach([Action.hold, .toggle, .handsFree, .command, .rewrite, .retake, .retry], id: \.rawValue) { action in
                    HStack { Text(action.title); Spacer(); shortcut(action) }
                }
                Text("For commands and retakes, press again to finish. Confirm with \(session.chord.rawValue)Return or cancel with Esc.").foregroundStyle(.secondary)
            }
        }
    }
    private func toggle() {
        if session.busy { voice.stop() }
        else if available == false { session.page = .models }
        else if didBlock { privacyPane("Microphone") }
        else if ready { session.start() }
    }
    private func choose() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.audio]
        picker.prompt = "Transcribe"
        picker.message = "Choose a voice note up to five minutes long. Use Meetings for longer files and video."
        if picker.runModal() == .OK, let url = picker.url { session.importNote(url) }
    }
    private func refresh() {
        microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        permitted = AXIsProcessTrusted()
    }
}

func privacyPane(_ name: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + name) {
        NSWorkspace.shared.open(url)
    }
}
func requestAccessibility() {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
    _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
}
