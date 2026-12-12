import Foundation
@main struct DeliveryChecks {
    @MainActor static func main() {
        let start = FieldIdentity(pid: 1, window: "Window", field: "Body", selection: NSRange(location: 7, length: 0))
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
