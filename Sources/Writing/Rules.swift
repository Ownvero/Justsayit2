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

/// Derived data belongs to a single dictionary version. A copied snapshot keeps
/// its own index when the user edits personal terms in a different window.
private final class VocabularyCache: @unchecked Sendable {
    struct Index {
        let aliases: [String: [WritingEntry]]
        let lengths: [String: [Int]]
        let hints: [String]

        init(_ entries: [WritingEntry]) {
            aliases = Dictionary(grouping: entries) { $0.heard.lowercased() }
            lengths = Dictionary(grouping: entries) { $0.heard.first?.lowercased() ?? "" }
                .mapValues { Set($0.map { $0.heard.count }).sorted(by: >) }
            var seen = Set<String>()
            hints = Array(entries.sorted { ($0.weight ?? 1) > ($1.weight ?? 1) }
                .map(\.preferred).filter { $0.count <= 100 && !$0.contains(where: \.isNewline)
                    && seen.insert($0.lowercased()).inserted }.prefix(100))
        }
    }
    private let lock = NSLock()
    private var cached: Index?
    func get(_ entries: [WritingEntry]) -> Index {
        lock.withLock {
            if let cached { return cached }
            let built = Index(entries)
            cached = built
            return built
        }
    }
}

struct WritingRules: Codable {
    private enum CodingKeys: String, CodingKey {
        case version, mode, routes, templates, literal, similarity, entries, snippets
    }
    private var vocabulary = VocabularyCache()
    var recognitionHints: [String] { vocabulary.get(entries).hints }
    var version = 2
    var mode = WritingMode.intelligent
    var routes = [String: WritingMode]()
    var templates = [WritingMode: String]()
    var literal = false
    var similarity = 0.7
    var entries = [WritingEntry]() { didSet { vocabulary = VocabularyCache() } }
    var snippets = [WritingEntry]()

    func format(_ raw: String, bundle: String?, english: Bool = true) -> String {
        let style = bundle.flatMap { routes[$0] } ?? mode
        guard !literal, style != .verbatim else { return raw }
        if english, case .snippet(let name) = VoiceCommand.parse(raw), let value = snippet(name) { return value }
        let finishSentence = english && (style == .professional || style == .email)
        let text = replace(raw, finishSentence: finishSentence) { english ? Self.styled($0, as: style) : $0 }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let pattern = templates[style], pattern.components(separatedBy: "{{text}}").count == 2 else { return text }
        return pattern.replacingOccurrences(of: "{{text}}", with: text)
    }

    private static func styled(_ raw: String, as style: WritingMode) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if style == .developer { return Self.code(text) }
        if style != .casual {
            text = text.rewrite(#"(?m)(^|[ \t])(?:(?:(?:um+|uh+|erm+)[, ]+|(?:Um+|Uh+|Erm+), +))+"#, "$1")
                .rewrite(#"(?im)(^|[.!?] +)(I|we|you|he|she|they|it)(?: +\2)+\b"#, "$1$2")
                .rewrite(#"(?m)(^|[.!?] +)the(?: +the)+\b"#, "$1the")
            text = corrected(text)
        }
        let marks = ["comma": ",", "full stop": ".", "question mark": "?", "exclamation mark": "!",
                     "colon": ":", "semicolon": ";", "new line": "\n", "new paragraph": "\n\n", "bullet point": "\n• "]
        let literal = #"(?<!\b(?:the|an|a|this|that|another|oxford|word|literal|say|said))"#
        let spoken = #"\b(comma|full stop|question mark|exclamation mark|colon(?! +(?:cancer|disease|health|surgery)\b)|semicolon|new line(?! +of\b)|new paragraph|bullet point)\b"#
        text = text.transform("(?im)" + literal + #"(?<! )(?:^| +)"# + spoken + #"[.,!?:;]?"#) {
            let key = $0.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)).lowercased()
            return marks[key] ?? $0
        }
        .rewrite(#"(?m)^ +"#, "")
        .rewrite(#"(?im)^(?:start heading +|heading +(?=[^\n]*\n))"#, "# ")
        .rewrite("• +", "• ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
        // "Next item" only has structure inside an explicitly started list.
        if text.localizedCaseInsensitiveContains("numbered list ") {
            text = text.transform(#"(?im)^numbered list +[^\n]+"#) { line in
                line.rewrite(#"(?i)^numbered list +"#, "")
                    .rewrite(#"(?i) +next item +"#, "\n")
                    .split(separator: "\n").enumerated().map { index, item in
                        "\(index + 1). \(item)"
                    }.joined(separator: "\n")
            }
        }
        if style == .email {
            text = text.rewrite(#"(?i)^((?:dear|hi|hello) [^,\n]{1,48},) +"#, "$1\n\n")
                .rewrite(#"(?i)([.!?]) +((?:kind regards|best wishes|many thanks),) +"#, "$1\n\n$2\n")
        }
        if style == .messaging || style == .casual { return text }
        text = text.transform(#"(?m)(?:^|[.!?] +)(?:# |• |\d+\. )?[a-z](?![A-Z])"#) { $0.uppercased() }
        return text
    }

    /// Match a narrow set of same-category repairs. Keep ambiguous phrases for review.
    private static func corrected(_ text: String) -> String {
        guard text.localizedCaseInsensitiveContains("scratch that") || text.localizedCaseInsensitiveContains("sorry")
            || text.localizedCaseInsensitiveContains("i mean") else { return text }
        let cue = #"(?i:, +(?:sorry,|I mean,?|scratch that,?) +| +scratch that +)"#
        let weekday = #"(?i:Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)"#
        let name = #"\p{Lu}\p{Ll}{1,30}"#
        let number = #"[0-9]{1,9}(?:\.[0-9]{1,4})?"#
        let pattern = #"(?<!\d,)(?<![\w’'./:+%£$€-])("# + weekday + "|" + name + "|[£$€]?" + number +
            ")" + cue + "(" + weekday + "|" + name + "|[£$€]?" + number + #")(?![\w’'/:%-]|[.,]\d)"#
        let blocked: Set<String> = ["no","not","nor","never","nothing","none","without","cannot","neither",
            "we","he","she","it","they","you","my","our","your","his","her","its","their","please",
            "will","can","could","must","would","shall","may","should","do","did","is","am","are","was","were"]
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var output = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: output),
                  let first = Range(match.range(at: 1), in: output),
                  let second = Range(match.range(at: 2), in: output) else { continue }
            let old = String(output[first]), new = String(output[second])
            guard !blocked.contains(old.lowercased()), !blocked.contains(new.lowercased()) else { continue }
            func category(_ token: String) -> String {
                if token.range(of: weekday, options: .regularExpression) != nil { return "day" }
                if let c = token.first, c.isLetter { return "name" }
                return String(token.prefix(while: { !$0.isNumber }))
            }
            let kind = category(old)
            guard kind == category(new) else { continue }
            let marker = output[first.upperBound..<second.lowerBound].lowercased()
            if kind == "name", !marker.contains("i mean") { continue }
            if kind.isEmpty, marker.contains("sorry") { continue }
            output.replaceSubrange(range, with: new)
        }
        return output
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

    // Preserve lexical tokens before both dictionary matching and spoken formatting.
    // Keep trailing sentence punctuation outside the protected span.
    private static let protectedText = try? NSRegularExpression(pattern: [
        #"`[^`\n]+`"#,
        #"(?i:\b(?:[a-z][a-z0-9+.-]*://|www\.)[^\s<>\"“”]+)"#,
        #"(?i:\b[\w.%+-]+@[\w.-]+\.\p{L}{2,}\b)"#,
        #"(?<![\w])(?:[.~]*[/\\]|[\w.-]+[/\\])[^\s<>\"“”]+"#,
        #"\b[\w-]+(?:\.[\w-]+)+(?:/[^\s<>\"]+)?"#,
        #"(?<!\w)[@#][\w-]+"#,
        #"\b(?:[\p{Ll}]+[\p{Lu}]\w*|[\p{L}\p{N}]*_\w+)\b"#
    ].joined(separator: "|"))

    /// One pass over the source, longest matching alias first. Expansions stay literal.
    private func replace(_ text: String, finishSentence: Bool, styling: (String) -> String) -> String {
        guard let protectedText = Self.protectedText else { return text }
        var spans = [String.Index: String.Index]()
        for match in protectedText.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            var end = range.upperBound
            while end > range.lowerBound, ".,!?;:".contains(text[text.index(before: end)]) {
                end = text.index(before: end)
            }
            if end > range.lowerBound { spans[range.lowerBound] = end }
        }
        // Reserve private-use scalars absent from the original to protect approved terms
        // from spoken commands, capitalisation and recursive dictionary expansion.
        let occupied = Set(text.unicodeScalars.map(\.value))
        var next: UInt32 = 0xF0000
        var substitutions = [Unicode.Scalar: String]()
        var literalTokens = Set<Unicode.Scalar>()
        let index = vocabulary.get(entries)
        let aliases = index.aliases, lengths = index.lengths
        func part(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" || c == "’" || c == "'" }
        func matchingAlias(at cursor: String.Index) -> (String.Index, String)? {
            guard !entries.isEmpty, cursor == text.startIndex || !part(text[text.index(before: cursor)]),
                  let sizes = lengths[text[cursor].lowercased()] else { return nil }
            for length in sizes {
                guard length > 0, let end = text.index(cursor, offsetBy: length, limitedBy: text.endIndex),
                      end == text.endIndex || !part(text[end]) else { continue }
                let fragment = text[cursor..<end]
                if let found = aliases[fragment.lowercased()]?.first(where: { !$0.sensitive || $0.heard == fragment }),
                   !fragment.indices.contains(where: { spans[$0] != nil }) {
                    return (end, found.preferred)
                }
            }
            return nil
        }
        var result = "", cursor = text.startIndex
        while cursor < text.endIndex {
            let ch = text[cursor]
            let end: String.Index
            let value: String
            let protected = spans[cursor] != nil
            if let bound = spans[cursor] {
                end = bound
                value = String(text[cursor..<end])
            } else if let match = matchingAlias(at: cursor) {
                (end, value) = match
            } else {
                result.append(ch)
                cursor = text.index(after: cursor)
                continue
            }
            while occupied.contains(next) { next += 1 }
            guard next <= 0xFFFFD, let token = Unicode.Scalar(next) else { return text }
            result.unicodeScalars.append(token)
            substitutions[token] = value
            if protected { literalTokens.insert(token) }
            next += 1
            cursor = end
        }
        var styled = styling(result)
        let signed = finishSentence && styled.range(of: #"(?i)\n(?:kind regards|best wishes|many thanks),\n[^\n]+$"#, options: .regularExpression) != nil
        if finishSentence, !signed, let scalar = styled.unicodeScalars.last, !literalTokens.contains(scalar),
           let last = (substitutions[scalar] ?? styled).last, last.isLetter || last.isNumber {
            styled += "."
        }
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
