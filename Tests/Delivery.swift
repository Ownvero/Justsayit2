import Foundation
@main struct DeliveryChecks {
    @MainActor static func main() {
        let start = FieldIdentity(pid: 1, window: "Window", field: "Body", selection: NSRange(location: 7, length: 0))
        precondition(TextEdges(left: "e", right: "w").wrap("two") == " two ")
        precondition(TextEdges(left: "e", right: ".").wrap(", please") == ", please")
        precondition(TextEdges(left: nil, right: "文").wrap("中文") == "中文")
        precondition(TextEdges(left: "(", right: ")").wrap("a.b") == "a.b")
        let id = UUID()
        var recovery = Recovery(id: id, bundle: "original.app")
        precondition(!recovery.take(id: id, bundle: "other.app", selectionLength: 0))
        precondition(!recovery.take(id: id, bundle: "original.app", selectionLength: 1))
        precondition(!recovery.take(id: UUID(), bundle: "original.app", selectionLength: 0))
        precondition(recovery.take(id: id, bundle: "original.app", selectionLength: 0))
        precondition(!recovery.take(id: id, bundle: "original.app", selectionLength: 0))
        var stale = start
        var count = 0
        for i in 0..<1000 {
            let pass = DeliveryPermit(start)
            stale = start
            switch i % 4 {
            case 0: stale.window = "Changed"
            case 1: stale.field = "Other"
            case 2: stale.pid = 2
            default: stale.selection.location += 1
            }
            precondition(!pass.attempt(current: stale) { count += 1 })
            let retry = DeliveryPermit(start)
            precondition(retry.attempt(current: start) { count += 1 })
            precondition(!retry.attempt(current: start) { count += 1 })
        }
        precondition(count == 1000)
        print("1,000 destination changes, matched attempts and duplicate refusals passed")
    }
}
