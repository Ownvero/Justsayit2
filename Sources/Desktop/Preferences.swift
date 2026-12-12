import SwiftUI
import UniformTypeIdentifiers

struct Preferences: View {
    @ObservedObject var session: Session
    @AppStorage("theme") private var theme = "System"
    @AppStorage("keepDays") private var retention = 0
    @AppStorage("edgeSpacing") private var edgeSpacing = false
    @AppStorage("capsuleTranscript") private var showWords = false
    @AppStorage("blocked") private var blocked = ""
    @AppStorage("rewrite") private var rewrite: Rewrite = .shorten
    @AppStorage("direction") private var direction = "Correct punctuation and keep the original tone."
    @AppStorage("translation") private var language = "fr"
    @State private var erase = false
    @State private var eraseMeetings = false
    @State private var backup: BackupChoice?
    var body: some View {
        Form {
            Section("General") {
                Picker("Appearance", selection: $theme) {
                    ForEach(["System","Light","Dark"], id: \.self) { Text($0) }
                }
                Picker("Shortcut modifiers", selection: Binding(get: { session.chord }, set: { session.bind($0) })) {
                    ForEach(Chord.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.disabled(session.busy)
                ForEach([Action.hold,.toggle,.handsFree,.command,.rewrite,.retake,.retry], id: \.rawValue) { action in
                    LabeledContent(action.title) {
                        if session.conflicts.contains(action) { Text("In use").foregroundStyle(.red) }
                        Keys(chord: session.chord, action: action)
                    }
                }
                Text("To retake, leave the cursor at the end of your last dictation. Within two minutes, press the retake shortcut, speak the new wording and press it again. Only the exact insertion is checked. Review before applying.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("Press Esc to cancel. For voice commands, press the shortcut again to finish. Try “uppercase”, “replace selection with…”, “insert snippet…”, “delete selection”, “move left”, “end of line”, “undo” or “redo”. Review changes before applying them.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("On-device editing") {
                Picker("Rewrite selection", selection: $rewrite) {
                    ForEach(Rewrite.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Translate into", selection: $language) {
                    ForEach(["ar","de","en","es","fr","hi","it","ja","ko","nl","pt","zh-Hans"], id: \.self) {
                        Text(Locale.current.localizedString(forIdentifier: $0) ?? $0).tag($0)
                    }
                }
                TextField("Apple Intelligence instruction", text: $direction, axis: .vertical).lineLimit(1...4)
                Text("Translation uses installed languages and the dictation language selected in Models. Apple Intelligence requires a compatible Mac. Review every proposed edit.").foregroundStyle(.secondary)
            }
            Section("Access") {
                HStack {
                    Button("Microphone settings…") { privacyPane("Microphone") }
                    Button("Accessibility settings…") { privacyPane("Accessibility") }
                }
                LabeledContent("Blocked apps") { Button("Choose app…", action: block) }
                ForEach(blocked.split(separator: "\n").map(String.init), id: \.self) { id in
                    HStack {
                        Text(id); Spacer()
                        Button("Remove") { blocked = blocked.split(separator: "\n").filter { $0 != id }.joined(separator: "\n") }
                    }
                }
                Toggle("Show live words in the floating recorder", isOn: $showWords)
                Toggle("Add spaces at the cursor", isOn: $edgeSpacing)
                Text("Spacing checks one character on either side in supported fields. This context is discarded immediately. Verbatim and developer modes preserve exact spacing. Voice edits read the requested selection. Screenshots are never used.").foregroundStyle(.secondary)
            }
            Section("Local history") {
                Picker("Save new dictations", selection: $retention) {
                    Text("Off").tag(0)
                    Text("For one day").tag(1)
                    Text("For seven days").tag(7)
                    Text("For 30 days").tag(30)
                    Text("Until I delete them").tag(-1)
                }.onChange(of: retention) { session.expireHistory() }
                Text("Home keeps your latest result until cleared or replaced. Dictation audio is discarded. Turning history off keeps existing entries. A shorter retention period removes older text.").foregroundStyle(.secondary)
                HStack {
                    Button("Back up history…") { backup = .save }
                    Button("Restore history…") { backup = .restore }
                    Spacer()
                    Button("Delete history…", role: .destructive) { erase = true }
                }
                Button("Delete all meetings and their audio…", role: .destructive) { eraseMeetings = true }
            }
            Section("Optional provider") { ProviderSettings() }
            Section("Local automation") { APIControls() }
            Section("About") {
                let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–"
                let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "–"
                Text("Just Say It 2 · \(version) (\(build)) · Development build")
                Button("View licences and attribution") {
                    if let url = Bundle.main.url(forResource: "NOTICE", withExtension: "txt") { NSWorkspace.shared.open(url) }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $backup) { ArchiveSheet(choice: $0, session: session) }
        .alert("Delete all dictations from this Mac?", isPresented: $erase) {
            Button("Delete", role: .destructive) {
                do { try LocalStore.shared.purge(); session.latest = nil; session.libraryRevision += 1 }
                catch { session.announce(error.localizedDescription, warning: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This clears Home and saved dictations. Existing backups are unchanged.") }
        .alert("Permanently delete all meetings and local audio?", isPresented: $eraseMeetings) {
            Button("Delete", role: .destructive) {
                do { try MeetingDesk.shared.eraseAll() }
                catch { session.announce(error.localizedDescription, warning: true) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func block() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier,
              !blocked.split(separator: "\n").contains(where: { $0 == id }) else { return }
        blocked += (blocked.isEmpty ? "" : "\n") + id
    }
}
private enum BackupChoice: String, Identifiable {
    case save = "Back up history", restore = "Restore history"
    var id: Self { self }
}
private struct ArchiveSheet: View {
    let choice: BackupChoice
    @ObservedObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var secret = ""
    @State private var check = ""
    @State private var issue = ""
    @State private var working = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(choice.rawValue).font(.title2)
            Text("This encrypted archive contains dictation history only. Restoring adds missing entries. Keep your password safe. It cannot be recovered.")
            SecureField("Password, at least 12 characters", text: $secret)
            if choice == .save { SecureField("Confirm password", text: $check) }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            HStack {
                if working { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Choose file…", action: proceed).keyboardShortcut(.defaultAction)
                    .disabled(secret.count < 12 || (choice == .save && check != secret))
            }
        }.padding(24).frame(width: 440).disabled(working).interactiveDismissDisabled(working)
    }
    private func proceed() {
        let picker = choice == .save ? NSSavePanel() : NSOpenPanel()
        picker.nameFieldStringValue = "Dictations.jsi"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        working = true
        let password = secret, saving = choice == .save
        Task {
            defer { working = false }
            do {
                try await Task.detached {
                    if saving {
                        try LocalStore.shared.sealHistory(password: password).write(to: url, options: .atomic)
                    } else {
                        let data = try Data(contentsOf: url, options: .mappedIfSafe)
                        try LocalStore.shared.restoreHistory(data, password: password)
                    }
                }.value
                session.expireHistory()
                session.libraryRevision += 1
                session.announce(saving ? "Encrypted backup saved" : "History restored")
                dismiss()
            } catch { issue = "Check the password, file and folder permissions." }
        }
    }
}
