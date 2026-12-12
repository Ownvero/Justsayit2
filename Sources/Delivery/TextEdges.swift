import Foundation

/// Classify and discard both neighbours. Preserve exact user spacing, paths and punctuation.
struct TextEdges {
    private let prefix: Bool
    private let suffix: Bool
    private static func joins(_ c: Character?) -> Bool {
        guard let c, c.isLetter || c.isNumber, let scalar = c.unicodeScalars.first else { return false }
        // Limit automatic spaces to scripts with predictable inter-word spacing.
        return scalar.value < 0x530
    }
    init(left: String?, right: String?) {
        prefix = Self.joins(left?.last) || left?.last.map { ".,;:!?)]}".contains($0) } == true
        suffix = Self.joins(right?.first)
    }
    func wrap(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        return (prefix && Self.joins(text.first) ? " " : "") + text +
            (suffix && (Self.joins(text.last) || text.last.map { ".,;:!?)]}".contains($0) } == true) ? " " : "")
    }
}
