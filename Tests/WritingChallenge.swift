import Foundation

/// Authored, synthetic recognition strings only. Report counts and failed case IDs, never dictation text.
@main struct WritingChallenge {
    struct Trial {
        let group: String
        let source: String
        let expected: String
        let mode: WritingMode
        let english: Bool

        init(_ group: String, _ source: String, _ expected: String? = nil,
             mode: WritingMode = .intelligent, english: Bool = true) {
            self.group = group
            self.source = source
            self.expected = expected ?? source
            self.mode = mode
            self.english = english
        }
    }

    static let trials: [Trial] = [
        .init("literal", "https://example.org/comma/new-line?lang=en"),
        .init("literal", "Contact max@comma.ai or visit docs.example.net/mark."),
        .init("literal", "support@studio.io", mode: .professional),
        .init("literal", "Deploy src/Project/Studio.swift and ./comma/data.json"),
        .init("literal", "Use `studio --comma` today"),
        .init("literal", "run myService.fetchData and my_variable", "Run myService.fetchData and my_variable"),
        .init("literal", "macOS and iPadOS support eSIM"),
        .init("literal", "npm run build", mode: .developer),
        .init("literal", "Meet Léa in the studio", "Meet Léa in the Studio Ltd"),
        .init("literal", "Update v2.0.1 on 12/03/2027 at 14:30"),
        .init("literal", "A £4,025.10 payment is due on 14 May."),
        .init("literal", "Check #studio and @studio in Slack"),
        .init("meaning", "I I will not send it to Sam", "I will not send it to Sam"),
        .init("meaning", "No no no, we never agreed to that"),
        .init("meaning", "We had had enough. It was very very cold."),
        .init("meaning", "I don't scratch that surface"),
        .init("meaning", "Please scratch that itch"),
        .init("meaning", "Never scratch that surface"),
        .init("meaning", "I will scratch that ticket"),
        .init("meaning", "Under no circumstances, scratch that surface"),
        .init("meaning", "Explain the Oxford comma and the question mark"),
        .init("meaning", "The new line of work is interesting"),
        .init("meaning", "Take a full stop at the sign"),
        .init("meaning", "We will not pay £14.75 on 8 June 2027"),
        .init("meaning", "The The is a band"),
        .init("meaning", "My name is Um Lee."),
        .init("meaning", "Um, uh, I I prefer green", "I prefer green"),
        .init("correction", "Friday scratch that Thursday", "Thursday"),
        .init("correction", "Meet Friday, scratch that, Thursday", "Meet Thursday"),
        .init("correction", "Meet on Friday, sorry, Thursday at noon", "Meet on Thursday at noon"),
        .init("correction", "Send it Tuesday, I mean Wednesday", "Send it Wednesday"),
        .init("correction", "Call Sam, I mean Alex, at noon", "Call Alex, at noon"),
        .init("correction", "The price is £15, sorry, £50", "The price is £50"),
        .init("correction", "Bring 15, I mean 50, copies", "Bring 50, copies"),
        .init("correction", "I cannot, I mean I will not sign."),
        .init("correction", "I will call on Friday, sorry, I am away then"),
        .init("correction", "I owe £40, sorry, €50"),
        .init("structure", "hello comma world full stop", "Hello, world."),
        .init("structure", "Is this ready question mark.", "Is this ready?"),
        .init("structure", "Yes comma, we are ready full stop.", "Yes, we are ready."),
        .init("structure", "heading launch plan new line check the dates", "# Launch plan\nCheck the dates"),
        .init("structure", "start heading next steps new paragraph confirm dates", "# Next steps\n\nConfirm dates"),
        .init("structure", "shopping list colon bullet point bread bullet point milk", "Shopping list:\n• Bread\n• Milk"),
        .init("structure", "numbered list check stock next item email Sam next item confirm", "1. Check stock\n2. Email Sam\n3. Confirm"),
        .init("structure", "new paragraph now what question mark", "Now what?"),
        .init("structure", "hello comma new line there", "Hello,\nThere"),
        .init("structure", "Hi Jo comma thanks for helping full stop kind regards comma Sam", "Hi Jo,\n\nThanks for helping.\n\nKind regards,\nSam", mode: .email),
        .init("structure", "I studied the colon and the semicolon"),
        .init("structure", "Hello. new paragraph. are you free question mark", "Hello.\n\nAre you free?"),
        .init("locale", "um die Ecke und die Straße", english: false),
        .init("locale", "اهلا وسهلا، كيف الحال؟", english: false),
        .init("locale", "新しい行。次は京都です。", english: false),
        .init("locale", "outra linha new paragraph", english: false),
        .init("locale", "Über das studio", "Über das Studio Ltd", english: false),
        .init("locale", "  uh new line   yes  ", mode: .verbatim),
        .init("locale", "I said comma", mode: .casual),
        .init("locale", "um okay comma yes", "okay, yes", mode: .messaging),
        .init("locale", "camel case last item", "lastItem", mode: .developer),
        .init("locale", "snake case last item", "last_item", mode: .developer),
        .init("locale", "src slash index dot swift", "src/index.swift", mode: .developer),
        .init("meaning", "Is it it or is it something else?"),
        .init("meaning", "She asked if it itches or hurts."),
        .init("meaning", "This is a guide to colon cancer"),
        .init("meaning", "This is a new line of products"),
        .init("meaning", "The amount is £1,500, I mean 2 million"),
        .init("meaning", "Not in 2026, sorry, 2027 is fully booked"),
        .init("meaning", "Ask Mr. Smith about 5.30 p.m."),
        .init("literal", "Save at https://studio.io?contact=studio&next=comma"),
        .init("literal", "Use #studio and https://studio.io. thank you", "Use #studio and https://studio.io. Thank you"),
        .init("structure", "Speak clearly exclamation mark! new line next steps", "Speak clearly!\nNext steps"),
        .init("structure", "numbered list two apples next item four oranges new paragraph that's all", "1. Two apples\n2. Four oranges\n\nThat's all"),
        .init("structure", "The next item is important"),
        .init("structure", "Send the report comma please full stop", "Send the report, please."),
        .init("locale", "Écoute : « new line » et full stop.", english: false),
        .init("locale", "メールは max@studio.jp へ", english: false),
    ]

    /// Stress a common starting word. Time conversion only with the same aliases and passage per revision.
    static func timing() {
        for count in [0, 100, 5000] {
            var rules = WritingRules()
            let source = "this is a long test of trying to analyse text and tell if things take too long or too much time with the text we have"
            for i in 0..<count { rules.entries.append(.init(heard: "the thing \(i)", preferred: "Hello")) }
            var samples = [UInt64]()
            for sequence in 0...31 {
                let start = DispatchTime.now().uptimeNanoseconds
                precondition(!rules.format(source, bundle: nil).isEmpty)
                if sequence > 0 { samples.append(DispatchTime.now().uptimeNanoseconds - start) }
            }
            samples.sort()
            print("\(count) entries, median \(samples[15] / 1_000) µs, p95 \(samples[29] / 1_000) µs")
        }
    }

    static func main() {
        if CommandLine.arguments.contains("--timing") { timing() }
        var failures = [Int]()
        var counts: [String: (correct: Int, total: Int)] = [:]
        for (i, item) in trials.enumerated() {
            var rules = WritingRules()
            rules.mode = item.mode
            rules.entries = [.init(heard: "studio", preferred: "Studio Ltd")]
            let result = rules.format(item.source, bundle: nil, english: item.english)
            counts[item.group, default: (0, 0)].total += 1
            if result == item.expected { counts[item.group]?.correct += 1 }
            else { failures.append(i + 1) }
        }
        for key in counts.keys.sorted() {
            if let row = counts[key] { print("\(key) \(row.correct)/\(row.total)") }
        }
        print("Exact conversions \(trials.count - failures.count)/\(trials.count)")
        if !failures.isEmpty {
            print("Mismatch IDs \(failures)")
            if !CommandLine.arguments.contains("--report") { exit(1) }
        }
    }
}
