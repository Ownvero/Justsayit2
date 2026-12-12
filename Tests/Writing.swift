import Foundation

@main enum WritingChecks {
    @MainActor static func main() throws {
        var rules = WritingRules()
        precondition(rules.format("um I I will not pay £42 new paragraph Call Sam on 23 May", bundle: nil)
            == "I will not pay £42\n\nCall Sam on 23 May")
        precondition(rules.format("I had had 3.14 litres, no no", bundle: nil) == "I had had 3.14 litres, no no")
        precondition(rules.format("Friday scratch that Thursday question mark", bundle: nil) == "Thursday?")
        precondition(rules.format("heading launch plan bullet point prepare bullet point test", bundle: nil)
            == "# Launch plan\n• Prepare\n• Test")
        rules.mode = .professional
        precondition(rules.format("send it", bundle: nil) == "Send it.")
        rules.mode = .email
        precondition(rules.format("Hi Terry comma new paragraph please come", bundle: nil) == "Hi Terry,\n\nPlease come.")
        rules.mode = .casual
        precondition(rules.format("ok.", bundle: nil) == "ok.")
        rules.mode = .messaging
        precondition(rules.format("um ok full stop", bundle: nil) == "ok.")
        rules.routes["com.apple.dt.Xcode"] = .developer
        precondition(rules.format("camel case last item", bundle: "com.apple.dt.Xcode") == "lastItem")
        precondition(rules.format("snake case last item", bundle: "com.apple.dt.Xcode") == "last_item")
        precondition(rules.format("src slash index dot swift", bundle: "com.apple.dt.Xcode") == "src/index.swift")
        rules.mode = .verbatim
        precondition(rules.format("  uh new paragraph  ", bundle: nil) == "  uh new paragraph  ")
        precondition(VoiceCommand.parse("Replace selection with Never Send.") == .replaceSelection("Never Send."))
        precondition(VoiceCommand.parse("delete selection.") == .deleteSelection)
        precondition(VoiceCommand.parse("undo and send") == nil)
        precondition(VoiceCommand.parse("I said delete selection") == nil)
        precondition(VoiceCommand.parse("insert snippet Signature") == .snippet("Signature"))
        rules.mode = .intelligent
        rules.entries = [.init(heard: "work", preferred: "studio"), .init(heard: "work area", preferred: "zone"),
                         .init(heard: "studio", preferred: "office"), .init(heard: "i os", preferred: "iOS")]
        precondition(rules.format("work area networking work", bundle: nil) == "zone networking studio")
        precondition(rules.format("i os", bundle: nil) == "iOS")
        var changed = rules
        changed.entries[1].preferred = "changed"
        precondition(changed.format("work area", bundle: nil) == "changed")
        precondition(rules.format("work area", bundle: nil) == "zone")
        changed.entries.removeAll()
        precondition(changed.format("work area", bundle: nil) == "Work area")
        let savedRules = try JSONEncoder().encode(rules)
        let restored = try JSONDecoder().decode(WritingRules.self, from: savedRules)
        precondition(restored.format("work area", bundle: nil) == "zone")
        precondition(restored.recognitionHints.contains("iOS"))
        precondition(!changed.recognitionHints.contains("iOS"))
        rules.snippets = [.init(heard: "signature", preferred: "Kind regards,\nStudio")]
        precondition(rules.format("Insert snippet signature.", bundle: nil) == "Kind regards,\nStudio")
        precondition(rules.format("signature", bundle: nil) == "Signature")
        rules.literal = true
        precondition(rules.format("Insert snippet signature.", bundle: nil) == "Insert snippet signature.")
        let legacy = Data(#"{"replacements":[{"from":["type script","tight script"],"to":"TypeScript"},{"triggers":"RUST","replacement":"Rust","caseSensitive":true}],"customWords":["Léa",{"text":"Neovim","weight":12}]}"#.utf8)
        let migrated = try WritingArchive.read(legacy, csv: false)
        precondition(migrated.map(\.heard) == ["type script","tight script","RUST","Léa","Neovim"])
        precondition(migrated[2].sensitive && migrated.last?.weight == 12)
        let rows = migrated + [WritingEntry(heard: "=1+1", preferred: "hello,\n\"world\"", excluded: ["one", "too"])]
        for csv in [false, true] {
            let data = try WritingArchive.write(rows, csv: csv)
            let decoded = try WritingArchive.read(data, csv: csv)
            precondition(decoded.map(\.heard) == rows.map(\.heard))
            precondition(decoded.last?.preferred == rows.last?.preferred && decoded.last?.excluded == rows.last?.excluded)
            if csv { precondition(!String(decoding: data, as: UTF8.self).contains("\"=1+1")) }
        }
        precondition((try? WritingArchive.read(Data(#"{"version":99,"entries":[]}"#.utf8), csv: false)) == nil)
        precondition((try? WritingArchive.read(Data("heard,preferred\nfoo,\"unfinished".utf8), csv: true)) == nil)
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = LocalStore(directory: directory)
        let desk = WritingDesk(store: database)
        try desk.remember(heard: "node jay ess", preferred: "Node.js")
        let reopened = WritingDesk(store: database)
        precondition(reopened.format("node jay ess", bundle: nil) == "Node.js")
        precondition(reopened.hints == ["Node.js"])
        let added = try reopened.merge([WritingEntry(heard: "node jay ess", preferred: "unwanted")] + migrated)
        precondition(added == migrated.count && reopened.hints.first == "Neovim")
        try reopened.remember(heard: "smith", preferred: "Smith")
        guard let proposal = reopened.suggestions(for: "Smyth").first else { fatalError("Missing match") }
        precondition(proposal.preferred == "Smith")
        try reopened.exclude("Smyth", from: proposal)
        precondition(reopened.suggestions(for: "Smyth").isEmpty)
        try reopened.remove(proposal.id, snippet: false)
        precondition(!WritingDesk(store: database).hints.contains("Smith"))
        try database.write("writing.v2", Data("bad data".utf8))
        let locked = WritingDesk(store: database)
        precondition(locked.format("um no", bundle: nil) == "um no")
        precondition((try? locked.remember(heard: "bad", preferred: "save")) == nil)
        var personal = WritingRules()
        personal.templates[.professional] = "Dear team,\n\n{{text}}\n\nBest"
        personal.routes["com.apple.mail"] = .professional
        precondition(personal.format("hello", bundle: "com.apple.mail") == "Dear team,\n\nHello.\n\nBest")
        precondition(personal.format("", bundle: "com.apple.mail").isEmpty)
        precondition(personal.format("um die Ecke", bundle: nil, english: false) == "um die Ecke")
        precondition(personal.format("hello", bundle: nil) == "Hello")
        var guarded = WritingRules()
        precondition(guarded.format("I don't scratch that surface", bundle: nil) == "I don't scratch that surface")
        precondition(guarded.format("I will not scratch that surface", bundle: nil) == "I will not scratch that surface")
        guarded.entries = [.init(heard: "rust", preferred: "RustLang", sensitive: true),
                           .init(heard: "comma ai", preferred: "comma.ai")]
        precondition(guarded.format("rust", bundle: nil) == "RustLang")
        precondition(guarded.format("Rust", bundle: nil) == "Rust")
        precondition(guarded.format("comma ai", bundle: nil) == "comma.ai")
        precondition(guarded.format("please pay £40.50 today", bundle: nil) == "Please pay £40.50 today")
        precondition(guarded.format("heading out now", bundle: nil) == "Heading out now")
        precondition(guarded.format("I will scratch that ticket", bundle: nil) == "I will scratch that ticket")
        precondition(guarded.format("We can scratch that name", bundle: nil) == "We can scratch that name")
        precondition(guarded.format("Meet Friday, scratch that, Thursday", bundle: nil) == "Meet Thursday")
        let edits = WritingDesk(store: LocalStore(directory: directory.appending(path: "edits")))
        let first = "Speak with Smyth after lunch."
        let last = "Speak with Smith after lunch."
        guard let suggestion = edits.suggestion(before: first, after: last) else { fatalError("Missing suggested spelling") }
        precondition(suggestion.heard == "Smyth" && suggestion.preferred == "Smith")
        precondition(edits.rules.entries.isEmpty)
        try edits.save(suggestion, snippet: false)
        precondition(edits.suggestion(before: first, after: last) == nil)
        precondition(edits.format(first, bundle: nil) == last)
        try edits.remove(suggestion.id, snippet: false)
        precondition(edits.format(first, bundle: nil) == first)
        precondition(edits.suggestion(before: "Use type script.", after: "Use TypeScript.")?.preferred == "TypeScript")
        precondition(edits.suggestion(before: "Bonjour Elise !", after: "Bonjour Élise !")?.preferred == "Élise")
        for (before, after) in [
            ("We will sign", "We will not sign"), ("I can go", "I cannot go"),
            ("Meet on Monday", "Meet on Sunday"), ("Pay £45", "Pay £46"),
            ("Pay sixty today", "Pay sixteen today"), ("At nineteen", "At ninety"),
            ("Try myPhone", "Try myPhones"),
            ("No more", "More"), ("It is 12 May", "It is 12 March"),
            ("Meet Smyth and Jane", "Meet Smith and Jayne"), ("Repeat repeat", "Repeat"),
            ("Email john@company.net", "Email jon@company.net"), ("Try src/Comms.swift", "Try src/Commas.swift"),
            ("Smyth, Smyth", "Smith, Smyth"), ("I love it", "I hate it"),
            ("Good!", "Good."), ("Hello", "Hello"), ("Go", "No"), ("", "Another draft")
        ] { precondition(edits.suggestion(before: before, after: after) == nil) }
        print("Writing checks passed")
    }
}
