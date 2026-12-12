import Foundation

enum WritingMode: String, Codable, CaseIterable, Identifiable {
    case intelligent, verbatim, professional, casual, email, messaging, developer
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    var guide: String {
        switch self {
        case .intelligent: "Trim hesitations and repeated starts. Format spoken punctuation and lists."
        case .verbatim: "Keep every character from recognition, including spoken instructions."
        case .professional: "Clean up speech, capitalise sentences and add a final stop."
        case .casual: "Keep conversational phrasing and hesitations. Format spoken punctuation."
        case .email: "Use sentence case and separate a greeting or sign-off from the body."
        case .messaging: "Trim hesitations and leave capitalisation and final punctuation as spoken."
        case .developer: "Say “camel case last item”, “snake case last item” or “src slash index dot swift”."
        }
    }
}

private extension String {
    func rewrite(_ pattern: String, _ template: String) -> String {
        replacingOccurrences(of: pattern, with: template, options: .regularExpression)
    }
    func transform(_ pattern: String, _ convert: (String) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return self }
        var output = self
        for match in regex.matches(in: self, range: NSRange(startIndex..., in: self)).reversed() {
            if let range = Range(match.range, in: output) {
                output.replaceSubrange(range, with: convert(String(output[range])))
            }
        }
        return output
    }
}

struct WritingRules: Codable {
    var version = 2
    var mode = WritingMode.intelligent
    var routes = [String: WritingMode]()
    var templates = [WritingMode: String]()
    var literal = false
    var similarity = 0.7
    var entries = [WritingEntry]()
    var snippets = [WritingEntry]()

    func format(_ raw: String, bundle: String?, english: Bool = true) -> String {
        let style = bundle.flatMap { routes[$0] } ?? mode
        guard !literal, style != .verbatim else { return raw }
        if english, case .snippet(let name) = VoiceCommand.parse(raw), let value = snippet(name) { return value }
        var text = replace(raw) { english ? Self.styled($0, as: style) : $0 }
        if english, (style == .professional || style == .email),
           let last = text.last, last.isLetter || last.isNumber { text += "." }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let pattern = templates[style], pattern.components(separatedBy: "{{text}}").count == 2 else { return text }
        return pattern.replacingOccurrences(of: "{{text}}", with: text)
    }

    private static func styled(_ raw: String, as style: WritingMode) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if style == .developer { return Self.code(text) }
        if style != .casual {
            text = text.rewrite(#"(?i)(^|[\s])(?:um+|uh+|erm+)[, ]+"#, "$1")
                .rewrite(#"(?i)\b(I|we|you|he|she|they|it|the)(?: +\1)+\b"#, "$1")
                .rewrite(#"(?im)(?<![\p{L}\p{N}'’_])(?!(?:not|no|never|nothing|without|cannot|neither|nor|will|shall|can|may|must|should|could|would)\b)(?:^\p{L}+[, ]+|\p{L}+, +)scratch that[, ]+(?=[\p{L}\p{N}])"#, "")
        }
        let marks = ["comma": ",", "full stop": ".", "question mark": "?", "exclamation mark": "!",
                     "new line": "\n", "new paragraph": "\n\n", "bullet point": "\n• "]
        text = text.transform(#"(?i) *\b(comma|full stop|question mark|exclamation mark|new line|new paragraph|bullet point)\b"#) {
            marks[$0.trimmingCharacters(in: .whitespaces).lowercased()] ?? $0
        }
        .rewrite(#"(?m)^ +"#, "")
        .rewrite(#"(?im)^(?:start heading +|heading +(?=[^\n]*\n))"#, "# ")
        .rewrite("• +", "• ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
        if style == .email {
            text = text.rewrite(#"(?i)^((?:dear|hi|hello) [^,\n]{1,48},) +"#, "$1\n\n")
                .rewrite(#"(?i)([.!?]) +((?:kind regards|best wishes|many thanks),) +"#, "$1\n\n$2\n")
        }
        if style == .messaging || style == .casual { return text }
        text = text.transform(#"(?m)(?:^|[.!?] +)(?:# |• )?[a-z](?![A-Z])"#) { $0.uppercased() }
        return text
    }

    private static func code(_ input: String) -> String {
        let symbols = ["dot": ".", "slash": "/", "backslash": "\\", "underscore": "_", "dash": "-",
                       "open paren": "(", "close paren": ")", "double colon": "::", "equals": " = ",
                       "semicolon": ";", "open bracket": "[", "close bracket": "]", "at sign": "@"]
        for prefix in ["camel case ", "snake case "] where input.lowercased().hasPrefix(prefix) {
            let parts = input.dropFirst(prefix.count).lowercased().split(separator: " ")
            if prefix.hasPrefix("snake") { return parts.joined(separator: "_") }
            return String(parts.first ?? "") + parts.dropFirst().map { $0.capitalized }.joined()
        }
        let keys = symbols.keys.sorted().joined(separator: "|")
        return input.transform("(?i) *\\b(" + keys + ")\\b *") {
            symbols[$0.trimmingCharacters(in: .whitespaces).lowercased()] ?? $0
        }
    }
}

enum VoiceCommand: Equatable {
    case replaceSelection(String), deleteSelection, uppercase, lowercase, undo, redo
    case moveLeft, moveRight, startOfLine, endOfLine, snippet(String)

    static func parse(_ raw: String) -> Self? {
        let spoken = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spoken.contains(where: \.isNewline) else { return nil }
        let command = spoken.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        if command.hasPrefix("replace selection with ") {
            let value = spoken.dropFirst("replace selection with ".count).trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : .replaceSelection(value)
        }
        if command.hasPrefix("insert snippet ") {
            let name = spoken.dropFirst("insert snippet ".count)
                .trimmingCharacters(in: CharacterSet(charactersIn: " .!?"))
            return name.isEmpty ? nil : .snippet(name)
        }
        switch command {
        case "delete selection": return .deleteSelection
        case "uppercase", "uppercase selection", "upper case": return .uppercase
        case "lowercase", "lowercase selection", "lower case": return .lowercase
        case "undo": return .undo
        case "redo": return .redo
        case "move left": return .moveLeft
        case "move right": return .moveRight
        case "start of line": return .startOfLine
        case "end of line": return .endOfLine
        default: return nil
        }
    }
}

struct WritingEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var heard: String
    var preferred: String
    var collection = "Personal"
    var sensitive = false
    var weight: Double?
    var excluded = [String]()

    var key: String { heard.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
}

extension WritingRules {
    func snippet(_ name: String) -> String? {
        snippets.first(where: { $0.key == name.lowercased() })?.preferred
    }

    /// One pass over the source, longest matching alias first. Expansions stay literal.
    private func replace(_ text: String, styling: (String) -> String) -> String {
        guard !entries.isEmpty else { return styling(text) }
        // Reserve private-use scalars absent from the original to protect approved terms
        // from spoken commands, capitalisation and recursive dictionary expansion.
        let occupied = Set(text.unicodeScalars.map(\.value))
        var next: UInt32 = 0xF0000
        var substitutions = [Unicode.Scalar: String]()
        let buckets = Dictionary(grouping: entries.sorted { $0.heard.count > $1.heard.count }) {
            $0.heard.first?.lowercased() ?? ""
        }
        func part(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" || c == "’" || c == "'" }
        var result = "", cursor = text.startIndex
        while cursor < text.endIndex {
            let ch = text[cursor]
            if (cursor == text.startIndex || !part(text[text.index(before: cursor)])),
               let candidates = buckets[ch.lowercased()],
               let match = candidates.first(where: { row in
                   guard let end = text.index(cursor, offsetBy: row.heard.count, limitedBy: text.endIndex),
                         end == text.endIndex || !part(text[end]) else { return false }
                   let slice = String(text[cursor..<end])
                   return row.sensitive ? slice == row.heard : slice.lowercased() == row.key
               }) {
                while occupied.contains(next) { next += 1 }
                guard next <= 0xFFFFD, let token = Unicode.Scalar(next) else { return text }
                result.unicodeScalars.append(token)
                substitutions[token] = match.preferred
                next += 1
                cursor = text.index(cursor, offsetBy: match.heard.count)
            } else {
                result.append(ch)
                cursor = text.index(after: cursor)
            }
        }
        let styled = styling(result)
        guard !substitutions.isEmpty else { return styled }
        var output = ""
        for scalar in styled.unicodeScalars {
            if let value = substitutions[scalar] { output += value }
            else { output.unicodeScalars.append(scalar) }
            if output.utf8.count > 131_072 { return text }
        }
        return output
    }
}
