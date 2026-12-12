import Foundation
@main struct RewriteChecks {
    static func main() async throws {
        let text = "We won't pay £12 for API v2."
        let tightened = try await Rewrite.shorten.apply("In order to test, " + text)
        precondition(tightened == "To test, " + text)
        let expanded = try await Rewrite.expand.apply("Can't go. I won't go.")
        precondition(expanded == "Cannot go. I will not go.")
        let nothing = try await Rewrite.shorten.apply(text)
        precondition(nothing == text)
        print("Conservative rewrite checks passed")
    }
}
