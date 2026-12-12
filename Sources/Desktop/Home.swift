import SwiftUI
import AVFoundation
import Speech

struct Home: View {
    @ObservedObject var session: Session
    @ObservedObject var voice: VoiceEngine
    @ObservedObject private var desk = WritingDesk.shared
    @AppStorage("voice.locale") private var locale = "en-GB"
    @State private var available: Bool?
    @State private var compare: Entry?
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var permitted = AXIsProcessTrusted()
    @Environment(\.scenePhase) private var scene
    @AppStorage("keepDays") private var keepDays = 0
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if session.latest == nil || session.busy {
                    introduction
                } else if let item = session.latest {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label(item.outcome.rawValue, systemImage: item.outcome == .delivered ? "checkmark.circle" : "text.alignleft")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(item.app).foregroundStyle(.secondary)
                        }
                        Text(item.text).font(.system(size: 18)).lineSpacing(4).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack {
                            Button("Copy", systemImage: "doc.on.doc") { session.copy(item.text) }
                            Button("Compare and edit…") { compare = item }
                            Spacer()
                            Button("Clear from Home") { session.latest = nil }
                        }
                    }
                }
                if available == false {
                    Button("Set up an offline language in Models…") { session.page = .models }
                }
                HStack(spacing: 16) {
                    if session.busy {
                        Button("Cancel", action: session.cancel)
                        Button("Finish", systemImage: "stop.fill", action: voice.stop)
                            .disabled(voice.phase != .listening).buttonStyle(.borderedProminent)
                    } else {
                        Button("Start dictation", systemImage: "mic.fill") { session.start() }
                            .buttonStyle(StartStyle()).keyboardShortcut(.return, modifiers: .command).disabled(available == false)
                        Button { session.page = .modes } label: {
                            HStack(spacing: 8) { Text(desk.modeName); Image(systemName: "chevron.right").font(.caption) }
                        }.buttonStyle(.plain).help("Choose a writing mode")
                    }
                    Spacer()
                    if !session.busy {
                        Label(keepDays == 0 ? "On device · History off" : (keepDays < 0 ? "On device · History on" : "History · \(keepDays) days"), systemImage: "lock")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }.controlSize(.large)
                Divider()
                if !permitted {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Dictate into other apps").font(.headline)
                            Text("Allow Accessibility to insert text at your cursor. You can try dictation here first.")
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button("Allow access…") { requestAccessibility() }
                    }
                }
                if microphone == .denied || microphone == .restricted {
                    Button("Allow microphone access in System Settings…") { privacyPane("Microphone") }
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("More ways to dictate").font(.headline)
                        Spacer()
                        Button("Customise…") { session.page = .settings }.buttonStyle(.plain).foregroundStyle(Color.voice)
                    }
                    ForEach([Action.toggle,.handsFree,.command,.rewrite], id: \.rawValue) { action in
                        HStack {
                            Text(action.title)
                            Spacer()
                            if session.conflicts.contains(action) { Text("Unavailable").foregroundStyle(.secondary) }
                            Keys(chord: session.chord, action: action)
                        }
                    }
                }
            }
            .padding(.vertical, 12).padding(.horizontal, 2)
        }
        .task(id: locale) {
            let installed = await SpeechTranscriber.installedLocales
            available = installed.contains { $0.identifier(.bcp47) == locale }
        }
        .onChange(of: scene) { refresh() }
        .onChange(of: session.busy) { refresh() }
        .onAppear { refresh() }
        .sheet(item: $compare) { item in EditorSheet(item: item, session: session) }
    }
    @ViewBuilder private var introduction: some View {
        VStack(alignment: .leading, spacing: 16) {
            if session.busy {
                HStack(spacing: 16) {
                    Meter(levels: session.levels).frame(width: 132, height: 36)
                    Text(voice.phase.label).font(.headline)
                }
                if !voice.partial.isEmpty {
                    Text(voice.partial).font(.title3).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text("Dictate at the cursor").font(.system(size: 28, weight: .medium))
                if session.conflicts.contains(.hold) {
                    Button("Shortcut in use. Choose another in Settings…") { session.page = .settings }
                } else {
                    HStack(spacing: 8) {
                        Text("Hold")
                        Keys(chord: session.chord, action: .hold)
                        Text("while you speak. Release to insert.")
                    }.font(.system(size: 15))
                }
                Text("Try a dictation here first. Your words will appear on Home.")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 144, alignment: .leading)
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

private struct StartStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var available
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .medium))
            .padding(.horizontal, 20).frame(height: 40)
            .foregroundStyle(scheme == .dark ? Color.black : .white)
            .background(Color.voice, in: RoundedRectangle(cornerRadius: 10))
            .opacity(!available ? 0.48 : (configuration.isPressed ? 0.78 : 1))
    }
}
