import SwiftUI

/// The caller supplies an explicit edit and the draft just before it.
struct CorrectionSuggestion: View {
    let before: String
    let after: String
    @ObservedObject private var desk = WritingDesk.shared
    @State private var saved: WritingEntry?
    @State private var issue: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let saved, desk.rules.entries.contains(saved) {
                HStack {
                    Label("Saved “\(saved.preferred)” in Dictionary", systemImage: "checkmark")
                    Spacer()
                    Button("Undo") {
                        do { try desk.remove(saved.id, snippet: false); self.saved = nil; issue = nil }
                        catch { issue = error.localizedDescription }
                    }
                }
            } else if let entry = desk.suggestion(before: before, after: after) {
                HStack(spacing: 8) {
                    Text("For future dictations").foregroundStyle(.secondary)
                    Text(verbatim: entry.heard).accessibilityLabel("Heard " + entry.heard)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(verbatim: entry.preferred).fontWeight(.medium).accessibilityLabel("Replace with " + entry.preferred)
                    Spacer(minLength: 4)
                    Button("Add to dictionary") {
                        do { try desk.save(entry, snippet: false); saved = entry; issue = nil }
                        catch { issue = error.localizedDescription }
                    }.fixedSize()
                }.fixedSize(horizontal: false, vertical: true)
            }
            if let issue { Text(issue).foregroundStyle(.red) }
        }
        .onChange(of: before) { clear() }
        .onChange(of: after) { clear() }
    }

    private func clear() { saved = nil; issue = nil }
}
