import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ModesView: View {
    @ObservedObject private var desk = WritingDesk.shared
    @State private var sample = ""
    @State private var issue = ""
    @State private var templateMode: WritingMode?

    private var current: WritingMode { desk.rules.mode }
    private var apps: [String] { desk.rules.routes.keys.sorted { appName($0) < appName($1) } }
    private let suggestions = [
        ("com.apple.mail", "Mail", WritingMode.email), ("com.microsoft.Outlook", "Outlook", .email),
        ("com.tinyspeck.slackmacgap", "Slack", .messaging), ("com.microsoft.teams2", "Teams", .messaging),
        ("com.microsoft.Word", "Word", .professional), ("notion.id", "Notion", .intelligent),
        ("com.openai.chat", "ChatGPT", .intelligent), ("com.anthropic.claudefordesktop", "Claude", .intelligent),
        ("com.apple.dt.Xcode", "Xcode", .developer), ("com.microsoft.VSCode", "Visual Studio Code", .developer)
    ]

    var body: some View {
        Form {
            if desk.locked { Text(WritingError.unavailable.localizedDescription).foregroundStyle(.red) }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            Section("Default writing style") {
                Picker("Mode", selection: setting(\.mode)) { options }
                    .disabled(desk.rules.literal)
                Text(desk.rules.literal ? WritingMode.verbatim.guide : current.guide)
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Toggle("Preserve exact wording in every app", isOn: setting(\.literal))
                if !desk.rules.literal, current != .verbatim {
                    LabeledContent("Text template") {
                        Button(desk.rules.templates[current] == nil ? "Add template…" : "Edit template…") {
                            templateMode = current
                        }
                    }
                }
            }
            Section {
                ForEach(apps, id: \.self) { id in
                    HStack(spacing: 12) {
                        Text(appName(id)).lineLimit(1).help(id)
                        Spacer()
                        Picker("Style for " + appName(id), selection: Binding(
                            get: { desk.rules.routes[id] ?? current },
                            set: { style in edit { $0.routes[id] = style } }
                        )) { options }.labelsHidden().fixedSize()
                        Button { edit { $0.routes[id] = nil } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).accessibilityLabel("Use default for " + appName(id))
                    }
                }
                HStack {
                    Text("Match the app active when you start speaking.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu("Add app") {
                        ForEach(suggestions, id: \.0) { id, title, mode in
                            Button(title + " · " + mode.name) { edit { $0.routes[id] = mode } }
                                .disabled(desk.rules.routes[id] != nil)
                        }
                        Divider()
                        Button("Choose another app…", action: chooseApp)
                    }.fixedSize()
                }
            } header: { Text("App overrides") } footer: {
                Text("Websites share their browser’s style. A separately installed web app can have its own style.")
            }.disabled(desk.rules.literal)
            Section("Try a phrase") {
                TextField("Dictation", text: $sample, prompt: Text("Type a phrase to preview the default mode"), axis: .vertical)
                    .lineLimit(1...4)
                if !sample.isEmpty {
                    Text(desk.format(sample, bundle: nil)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("For an English list, try “numbered list check dates next item call Sam”. Say “new paragraph” to start a new section. Other languages keep their original phrasing.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $templateMode) { style in
            TemplateEditor(style: style, pattern: desk.rules.templates[style] ?? "{{text}}")
        }
        .disabled(desk.locked)
    }

    @ViewBuilder private var options: some View {
        ForEach(WritingMode.allCases) { Text($0.name).tag($0) }
    }

    private func appName(_ id: String) -> String {
        if let known = suggestions.first(where: { $0.0 == id }) { return known.1 }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent ?? id
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK else { return }
        guard let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else {
            issue = "Choose a Mac application with a bundle identifier."
            return
        }
        edit { $0.routes[id] = $0.routes[id] ?? current }
    }

    private func setting<T>(_ path: WritableKeyPath<WritingRules, T>) -> Binding<T> {
        Binding(get: { desk.rules[keyPath: path] }, set: { value in edit { $0[keyPath: path] = value } })
    }

    private func edit(_ mutate: (inout WritingRules) -> Void) {
        do { try desk.update(mutate); issue = "" }
        catch { issue = error.localizedDescription }
    }
}

private struct TemplateEditor: View {
    let style: WritingMode
    @State var pattern: String
    @State private var issue = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(style.name + " template").font(.title2)
            Text("Place {{text}} once where the dictation belongs. Everything else is inserted literally.")
            TextEditor(text: $pattern).font(.body.monospaced()).frame(height: 156)
                .accessibilityLabel("Template")
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            HStack {
                Button("Remove template", role: .destructive) { save(nil) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(pattern) }.keyboardShortcut(.defaultAction)
                    .disabled(pattern.components(separatedBy: "{{text}}").count != 2 || pattern.count > 8192)
            }
        }.padding(24).frame(width: 480)
    }

    private func save(_ template: String?) {
        do { try WritingDesk.shared.update { $0.templates[style] = template }; dismiss() }
        catch { issue = error.localizedDescription }
    }
}
