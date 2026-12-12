import SwiftUI
import AppKit
import AVFoundation

@MainActor private final class Lifecycle: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let meeting = MeetingDesk.shared
        Session.shared.cancel()
        guard meeting.isRecording else { return .terminateNow }
        meeting.stop()
        Task { @MainActor in
            for _ in 0..<100 {
                if !meeting.isRecording { sender.reply(toApplicationShouldTerminate: true); return }
                try? await Task.sleep(for: .milliseconds(100))
            }
            sender.reply(toApplicationShouldTerminate: false)
        }
        return .terminateLater
    }
}

@main struct JustSayIt: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var lifecycle
    @StateObject private var session = Session.shared
    @StateObject private var meetings = MeetingDesk.shared
    @Environment(\.openWindow) private var openWindow
    @AppStorage("theme") private var theme = "System"

    var body: some Scene {
        Window("Just Say It 2", id: "workspace") {
            Workspace(session: session, meetings: meetings)
                .preferredColorScheme(theme == "System" ? nil : (theme == "Dark" ? .dark : .light))
                .onAppear {
                    session.setUp()
                    #if SNAPSHOTS
                    Snapshot.run(session)
                    #endif
                }
        }
        .defaultSize(width: 976, height: 680)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { show(.settings) }.keyboardShortcut(",")
            }
            CommandMenu("Dictation") {
                Button("Search Just Say It…") {
                    show(session.page ?? .home)
                    session.showFinder = true
                }.keyboardShortcut("k")
                Divider()
                Button(session.busy ? "Stop dictation" : "Dictate on Home") {
                    if session.busy { session.voice.stop() } else { show(.home); session.start() }
                }.keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(session.readingFile || session.pending)
                Button("Cancel", action: session.cancel).disabled(!session.busy)
            }
        }
        MenuBarExtra {
            if meetings.isRecording {
                Button("Stop meeting recording", action: meetings.stop).disabled(meetings.stopping)
                Divider()
            }
            if session.busy {
                Button("Cancel", action: session.cancel)
            }
            Button("Open Just Say It") { show(.home) }
            Button("Search…") { show(session.page ?? .home); session.showFinder = true }
            if let latest = session.latest {
                Button("Copy last dictation") { session.copy(latest.text) }
            }
            Button("Meetings") { show(.meetings) }
            Button("Settings…") { show(.settings) }
            Divider()
            Button("Quit Just Say It") { NSApp.terminate(nil) }
        } label: {
            Label(meetings.isRecording ? "Recording meeting" : "Just Say It",
                  systemImage: meetings.isRecording ? "record.circle.fill" : session.busy ? "mic.fill" : "waveform")
        }
    }
    private func show(_ page: Page) {
        session.page = page
        openWindow(id: "workspace")
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct Workspace: View {
    @ObservedObject var session: Session
    @ObservedObject var meetings: MeetingDesk
    @State private var hover: Page?
    @AppStorage("voice.locale") private var locale = "en-GB"
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 36, height: 36)
                    Text("Just Say It").font(.system(size: 17, weight: .semibold))
                }.padding(.leading, 4).padding(.bottom, 12)
                Button { session.showFinder = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                        Text("Search")
                        Spacer()
                        Text("⌘K").font(.callout)
                    }
                    .foregroundStyle(.secondary).padding(.horizontal, 12).frame(height: 32)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Search Just Say It").padding(.bottom, 12)
                ForEach(Array(Page.allCases.enumerated()), id: \.offset) { i, page in
                    if page == .dictionary || page == .meetings { Divider().padding(8) }
                    if page == .models { Spacer() }
                    Button { session.page = page } label: {
                        HStack(spacing: 12) {
                            Image(systemName: page.icon).font(.system(size: 15)).frame(width: 20)
                            Text(page.rawValue).font(.system(size: 14))
                            Spacer()
                            if page == .meetings && meetings.isRecording {
                                Circle().fill(.red).frame(width: 8, height: 8).accessibilityLabel("Recording")
                            }
                        }
                        .foregroundStyle(session.page == page ? Color.voice : .primary)
                        .fontWeight(session.page == page ? .medium : .regular)
                        .padding(.horizontal, 12).frame(height: 36)
                        .background(session.page == page ? Color.voice.opacity(0.11) :
                                      hover == page ? .primary.opacity(0.05) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(KeyEquivalent(Character(String(i+1))))
                    .accessibilityAddTraits(page == session.page ? .isSelected : [])
                    .onHover { hover = $0 ? page : nil }
                }
            }
            .padding(.horizontal, 16).padding(.top, 48).padding(.bottom, 20)
            .frame(width: 212)
            .background(solid ? AnyShapeStyle(Color(nsColor: .controlBackgroundColor)) : AnyShapeStyle(.regularMaterial))
            Rectangle().fill(.primary.opacity(0.09)).frame(width: 1)
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center) {
                    Text(session.page == .home ? "Dictation" : (session.page ?? .home).rawValue)
                        .font(.system(size: 25, weight: .medium)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if meetings.isRecording && session.page != .meetings {
                        Button("Stop recording", systemImage: "stop.circle.fill", action: meetings.stop)
                            .disabled(meetings.stopping).foregroundStyle(.red)
                    } else if session.page != .models {
                        Button { session.page = .models } label: {
                            Label(Locale.current.localizedString(forIdentifier: locale) ?? locale, systemImage: "globe")
                                .font(.callout).foregroundStyle(.secondary)
                        }.buttonStyle(.plain).help("Choose a dictation language")
                    }
                }.frame(height: 36)
                if !session.message.isEmpty {
                    HStack {
                        Label(session.message, systemImage: session.warning ? "exclamationmark.triangle" : "checkmark.circle")
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Dismiss", systemImage: "xmark") { session.message = "" }.labelsHidden().buttonStyle(.plain)
                    }.padding(12).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                }
                pane.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(.horizontal, 32).padding(.top, 36).padding(.bottom, 24)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 900, minHeight: 636)
        .tint(.voice)
        .ignoresSafeArea(.container, edges: .top)
        .sheet(isPresented: $session.showFinder) { FinderSheet(session: session) }
    }
    @ViewBuilder private var pane: some View {
        switch session.page ?? .home {
        case .home: Home(session: session, voice: session.voice)
        case .history: HistoryView(session: session)
        case .modes: ModesView()
        case .snippets: SnippetsView()
        case .dictionary: DictionaryView()
        case .meetings: MeetingsView()
        case .models: ModelsView()
        case .settings: Preferences(session: session)
        }
    }
}

struct KeyCap: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 8).frame(height: 26)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.14)))
    }
}
struct Keys: View {
    let chord: Chord
    let action: Action
    var body: some View {
        HStack(spacing: 4) {
            KeyCap(text: chord.rawValue)
            KeyCap(text: action.suffix)
        }.accessibilityElement(children: .combine)
    }
}
