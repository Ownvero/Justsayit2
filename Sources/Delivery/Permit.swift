import Foundation

struct FieldIdentity<Element: Equatable>: Equatable {
    var pid: pid_t
    var window: Element
    var field: Element
    var selection: NSRange
}

/// One shot, including on an ambiguous AX timeout. No blind retries.
@MainActor final class DeliveryPermit<Element: Equatable> {
    private let original: FieldIdentity<Element>
    private var used = false
    init(_ original: FieldIdentity<Element>) { self.original = original }
    func attempt(current: FieldIdentity<Element>?, perform: () -> Void) -> Bool {
        guard !used else { return false }
        used = true
        guard current == original else { return false }
        perform()
        return true
    }
}

/// Issued only for a dictation that stopped before the first write. A recovery
/// always requires a fresh target, review and a separate confirmation.
struct Recovery {
    let id: UUID
    let bundle: String
    private(set) var used = false
    init(id: UUID, bundle: String) { self.id = id; self.bundle = bundle }
    mutating func take(id: UUID, bundle: String, selectionLength: Int) -> Bool {
        guard !used, self.id == id, self.bundle == bundle, selectionLength == 0 else { return false }
        used = true
        return true
    }
}
