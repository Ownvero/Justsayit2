import AppKit
import ApplicationServices

enum DeliveryFailure: LocalizedError {
    case permission, blocked, unsupported, changed, uncertain, selection
    var errorDescription: String? {
        switch self {
        case .permission: return "Allow Accessibility in System Settings to dictate into another app."
        case .blocked: return "Dictation is disabled in this app or protected field."
        case .unsupported: return "Choose an editable text field, or dictate on Home and copy the result."
        case .changed: return "The destination changed. Nothing was inserted."
        case .uncertain: return "Check the destination before copying. Insertion could not be confirmed."
        case .selection: return "Select text in an editable field first."
        }
    }
}

struct Element: Equatable {
    let ref: AXUIElement
    static func == (lhs: Self, rhs: Self) -> Bool { CFEqual(lhs.ref, rhs.ref) }
    func read(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(ref, name as CFString, &value) == .success else { return nil }
        return value
    }
    // Optional AX attributes are absent on some native text views. A failed read
    // or unexpected type is different from explicit lack of support.
    func securityAttribute<T>(_ name: String, type: T.Type) throws -> T? {
        var value: CFTypeRef?
        let response = AXUIElementCopyAttributeValue(ref, name as CFString, &value)
        if response == .attributeUnsupported || (response == .noValue && name == kAXSubroleAttribute) { return nil }
        guard response == .success, let typed = value as? T else { throw DeliveryFailure.unsupported }
        return typed
    }
    func child(_ name: String) -> Element? {
        guard let value = read(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return Element(ref: value as! AXUIElement)
    }
    var range: NSRange? {
        guard let v = read(kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var r = CFRange()
        guard AXValueGetValue(v as! AXValue, .cfRange, &r), r.location >= 0, r.length >= 0 else { return nil }
        return NSRange(location: r.location, length: r.length)
    }
    func canSet(_ name: String) -> Bool {
        var editable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(ref, name as CFString, &editable) == .success && editable.boolValue
    }
}

@MainActor final class Destination {
    let name: String
    let bundle: String
    private let stamp: FieldIdentity<Element>
    private let permit: DeliveryPermit<Element>
    var range: NSRange { stamp.selection }
    private var field: Element { stamp.field }

    private init(_ stamp: FieldIdentity<Element>, name: String, bundle: String) {
        self.stamp = stamp
        self.name = name
        self.bundle = bundle
        permit = DeliveryPermit(stamp)
    }

    static func capture(expectedPID: pid_t? = nil) throws -> Destination {
        guard AXIsProcessTrusted() else { throw DeliveryFailure.permission }
        guard let front = NSWorkspace.shared.frontmostApplication,
              let bundle = front.bundleIdentifier,
              expectedPID == nil || front.processIdentifier == expectedPID else { throw DeliveryFailure.changed }
        let blocked = UserDefaults.standard.string(forKey: "blocked") ?? ""
        guard !blocked.components(separatedBy: .newlines).contains(where: {
            $0.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(bundle) == .orderedSame
        }) else { throw DeliveryFailure.blocked }
        let pid = front.processIdentifier
        let app = Element(ref: AXUIElementCreateApplication(pid))
        AXUIElementSetMessagingTimeout(app.ref, 0.35)
        guard let window = app.child(kAXFocusedWindowAttribute),
              let field = app.child(kAXFocusedUIElementAttribute),
              field.child(kAXWindowAttribute) == window else { throw DeliveryFailure.unsupported }
        var fieldPID: pid_t = 0
        guard AXUIElementGetPid(field.ref, &fieldPID) == .success, fieldPID == pid else { throw DeliveryFailure.changed }
        let role = field.read(kAXRoleAttribute) as? String
        let subrole = try field.securityAttribute(kAXSubroleAttribute, type: String.self)
        guard subrole != kAXSecureTextFieldSubrole,
              try field.securityAttribute("AXProtectedContent", type: Bool.self) != true,
              try field.securityAttribute("AXValueProtected", type: Bool.self) != true else { throw DeliveryFailure.blocked }
        guard [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role),
              try field.securityAttribute(kAXEnabledAttribute, type: Bool.self) != false,
              field.canSet(kAXSelectedTextAttribute),
              let range = field.range else { throw DeliveryFailure.unsupported }
        let stamp = FieldIdentity(pid: pid, window: window, field: field, selection: range)
        return Destination(stamp, name: front.localizedName ?? bundle, bundle: bundle)
    }

    private func current() -> FieldIdentity<Element>? {
        try? Destination.capture(expectedPID: stamp.pid).stamp
    }
    /// Only called by a user-initiated command or rewrite.
    func selected() throws -> String {
        guard current() == stamp, range.length > 0, range.length <= 32_768,
              let text = field.read(kAXSelectedTextAttribute) as? String,
              text.utf16.count == range.length else { throw DeliveryFailure.selection }
        return text
    }

    func insert(_ text: String, replacing original: String? = nil) throws {
        guard range.length == 0 || original != nil else { throw DeliveryFailure.changed }
        if let original, try selected() != original { throw DeliveryFailure.changed }
        try dispatch(kAXSelectedTextAttribute, text as CFString)
    }

    private func dispatch(_ name: String, _ value: CFTypeRef) throws {
        var outcome = AXError.failure
        guard permit.attempt(current: current(), perform: {
            outcome = AXUIElementSetAttributeValue(field.ref, name as CFString, value)
        }) else { throw DeliveryFailure.changed }
        guard outcome == .success else { throw DeliveryFailure.uncertain }
    }

    func move(right: Bool) throws {
        let offset = right ? NSMaxRange(range) + (range.length == 0 ? 1 : 0)
                           : max(0, range.location - (range.length == 0 ? 1 : 0))
        try placeCursor(offset)
    }
    func line(end: Bool) throws {
        func query(_ name: String, _ argument: NSNumber) -> CFTypeRef? {
            var result: CFTypeRef?
            guard AXUIElementCopyParameterizedAttributeValue(field.ref, name as CFString, argument, &result) == .success else { return nil }
            return result
        }
        var r = CFRange()
        guard current() == stamp,
              let line = query(kAXLineForIndexParameterizedAttribute, range.location as NSNumber) as? NSNumber,
              let v = query(kAXRangeForLineParameterizedAttribute, line), CFGetTypeID(v) == AXValueGetTypeID(),
              AXValueGetValue(v as! AXValue, .cfRange, &r) else { throw DeliveryFailure.unsupported }
        try placeCursor(r.location + (end ? r.length : 0))
    }
    private func placeCursor(_ offset: Int) throws {
        var r = CFRange(location: offset, length: 0)
        guard field.canSet(kAXSelectedTextRangeAttribute), let v = AXValueCreate(.cfRange, &r) else { throw DeliveryFailure.unsupported }
        try dispatch(kAXSelectedTextRangeAttribute, v)
    }
    func editMenu(redo: Bool) throws {
        let app = Element(ref: AXUIElementCreateApplication(stamp.pid))
        func children(_ e: Element) -> [Element] {
            (e.read(kAXChildrenAttribute) as? [AXUIElement] ?? []).map(Element.init)
        }
        let verb = redo ? "Redo" : "Undo"
        guard let bar = app.child(kAXMenuBarAttribute),
              let edit = children(bar).first(where: { $0.read(kAXTitleAttribute) as? String == "Edit" }),
              let menu = children(edit).first,
              let item = children(menu).first(where: {
                 guard let label = $0.read(kAXTitleAttribute) as? String else { return false }
                 return (label == verb || label.hasPrefix(verb + " ")) && ($0.read(kAXEnabledAttribute) as? Bool == true)
              }) else { throw DeliveryFailure.unsupported }
        var result = AXError.failure
        guard permit.attempt(current: current(), perform: {
            result = AXUIElementPerformAction(item.ref, kAXPressAction as CFString)
        }) else { throw DeliveryFailure.changed }
        guard result == .success else { throw DeliveryFailure.uncertain }
    }
}

extension Element {
    /// Request a bounded UTF-16 range. Never fall back to reading the field's value.
    func substring(_ range: NSRange) -> String? {
        guard range.location >= 0, (1...32768).contains(range.length) else { return nil }
        var r = CFRange(location: range.location, length: range.length)
        guard let argument = AXValueCreate(.cfRange, &r) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(ref, kAXStringForRangeParameterizedAttribute as CFString,
                                                          argument, &result) == .success,
              let text = result as? String, text.utf16.count == range.length else { return nil }
        return text
    }
}

extension Destination {
    /// Spacing looks at one code unit on either side only on explicit opt-in.
    func dictate(_ text: String, spacing: Bool) throws -> InsertionReceipt {
        guard range.length == 0, !text.isEmpty, current() == stamp else { throw DeliveryFailure.changed }
        let edges = spacing ? TextEdges(
            left: field.substring(NSRange(location: range.location-1, length: 1)),
            right: field.substring(NSRange(location: range.location, length: 1))
        ) : TextEdges(left: nil, right: nil)
        let rendered = edges.wrap(text)
        try insert(rendered)
        return InsertionReceipt(original: stamp, inserted: rendered, edges: edges)
    }
}

/// Expiring capability for one user-requested retake in the same text field.
/// Store only the exact insertion and spacing decisions, never nearby text.
@MainActor final class InsertionReceipt {
    private let original: FieldIdentity<Element>
    private let inserted: String
    private let edges: TextEdges
    private let deadline = ContinuousClock.now.advanced(by: .seconds(120))
    private var consumed = false
    fileprivate init(original: FieldIdentity<Element>, inserted: String, edges: TextEdges) {
        self.original = original
        self.inserted = inserted
        self.edges = edges
    }
    private var written: NSRange { NSRange(location: original.selection.location, length: inserted.utf16.count) }
    private func sameTarget(_ range: NSRange) -> Destination? {
        guard let destination = try? Destination.capture(expectedPID: original.pid),
              destination.matches(original, at: range) else { return nil }
        return destination
    }
    func validate() throws {
        guard !consumed, ContinuousClock.now < deadline, written.length <= 32768,
              sameTarget(NSRange(location: NSMaxRange(written), length: 0)) != nil,
              let current = original.field.substring(written), current.utf16.elementsEqual(inserted.utf16)
        else { throw DeliveryFailure.changed }
    }
    func replace(with text: String) throws -> InsertionReceipt {
        guard !text.isEmpty else { throw DeliveryFailure.selection }
        try validate()
        consumed = true
        let caret = NSRange(location: NSMaxRange(written), length: 0)
        var r = CFRange(location: written.location, length: written.length)
        guard let current = sameTarget(caret), let value = AXValueCreate(.cfRange, &r) else { throw DeliveryFailure.changed }
        try current.select(value)
        guard let selected = sameTarget(written), try selected.selected().utf16.elementsEqual(inserted.utf16) else {
            throw DeliveryFailure.changed
        }
        let rendered = edges.wrap(text)
        try selected.insert(rendered, replacing: inserted)
        return InsertionReceipt(original: original, inserted: rendered, edges: edges)
    }
}

extension Destination {
    fileprivate func matches(_ original: FieldIdentity<Element>, at range: NSRange) -> Bool {
        var check = original
        check.selection = range
        return stamp == check
    }
    fileprivate func select(_ value: AXValue) throws {
        guard field.canSet(kAXSelectedTextRangeAttribute) else { throw DeliveryFailure.unsupported }
        try dispatch(kAXSelectedTextRangeAttribute, value)
    }
}
