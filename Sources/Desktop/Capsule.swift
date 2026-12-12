import AppKit
import SwiftUI

extension Color {
    static let voice = Color(nsColor: NSColor(name: nil) { look in
        look.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.34, green: 0.84, blue: 0.74, alpha: 1)
            : NSColor(srgbRed: 0, green: 0.39, blue: 0.34, alpha: 1)
    })
}

struct Meter: View {
    let levels: [Double]
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Canvas { context, size in
            let bars: [Double] = still ? [levels.last ?? 0] : Array(repeating: 0, count: max(0, 27-levels.count)) + levels
            let width = size.width / CGFloat(bars.count)
            for (index, sample) in bars.enumerated() {
                let height = max(3, size.height * CGFloat(sample))
                let box = CGRect(x: CGFloat(index)*width, y: (size.height-height)/2, width: max(2, width-2), height: height)
                context.fill(Path(roundedRect: box, cornerRadius: 2), with: .color(.voice))
            }
        }
        .accessibilityLabel("Microphone level")
        .accessibilityValue("\(Int((levels.last ?? 0) * 100)) percent")
    }
}

extension VoicePhase {
    var label: String {
        switch self {
        case .idle: "Preparing edit"
        case .starting: "Starting microphone"
        case .listening: "Listening"
        case .finishing: "Transcribing"
        }
    }
}

@MainActor final class CapsulePanel: NSPanel {
    init(session: Session) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .floating
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        contentView = NSHostingView(rootView: RecordingCapsule(session: session, voice: session.voice))
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    func present(expanded: Bool = false) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? .main else { return }
        let safe = screen.visibleFrame
        let width = min(safe.width - 24, expanded ? 460 : 356)
        let height: CGFloat = expanded ? 236 : UserDefaults.standard.bool(forKey: "capsuleTranscript") ? 132 : 80
        let top = min(safe.maxY, screen.frame.maxY - screen.safeAreaInsets.top)
        setFrame(NSRect(x: safe.midX-width/2, y: top-height-8, width: width, height: height), display: true)
        orderFrontRegardless()
    }
}

private struct RecordingCapsule: View {
    @ObservedObject var session: Session
    @ObservedObject var voice: VoiceEngine
    @AppStorage("capsuleTranscript") private var showWords = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if session.pending {
                HStack {
                    Text((session.isRetaking ? "Retake in " : "Review in ") + session.targetName).font(.headline).lineLimit(1)
                    Spacer()
                    Button("Cancel", action: session.cancel)
                    Button("Apply " + session.chord.rawValue + "↩", action: session.apply).buttonStyle(.borderedProminent)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if !session.previous.isEmpty {
                            Text("Original").font(.caption).foregroundStyle(.secondary)
                            Text(verbatim: session.previous).foregroundStyle(.secondary)
                            Divider()
                            Text("Proposed edit").font(.caption).foregroundStyle(Color.voice)
                        }
                        Text(verbatim: session.preview)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if session.busy {
                HStack(spacing: 12) {
                    if voice.phase == .listening {
                        Meter(levels: session.levels).frame(width: 92, height: 24)
                    } else { ProgressView().controlSize(.small) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.isRetaking && voice.phase == .listening ? "Retaking" : voice.phase.label).font(.headline)
                        Text(session.targetName + " · " + session.activeMode).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if voice.phase == .listening {
                        Button("Finish", systemImage: "stop.fill", action: voice.stop).labelsHidden()
                    }
                    Button("Cancel", systemImage: "xmark", action: session.cancel).labelsHidden()
                }
                .buttonStyle(.borderless)
                if showWords && !voice.partial.isEmpty {
                    Text(verbatim: String(voice.partial.suffix(160))).lineLimit(2).truncationMode(.head)
                }
            } else {
                Label(session.message, systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16).frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.primary.opacity(0.12)))
        .padding(4).tint(.voice)
    }
}
