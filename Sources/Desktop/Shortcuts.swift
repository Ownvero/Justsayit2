import Carbon
import SwiftUI

enum Action: UInt32, CaseIterable {
    case hold = 1, toggle, handsFree, command, rewrite, retry, cancel, confirm, retake
    var title: String {
        switch self {
        case .hold: "Hold to speak"
        case .toggle: "Start or stop"
        case .handsFree: "Stop after silence"
        case .command: "Voice command"
        case .rewrite: "Rewrite selection"
        case .retry: "Retry held dictation"
        case .retake: "Retake last dictation"
        case .cancel: "Cancel"
        case .confirm: "Apply edit"
        }
    }
    var suffix: String {
        switch self {
        case .hold: "Space"
        case .toggle: "D"
        case .handsFree: "H"
        case .command: "E"
        case .rewrite: "R"
        case .retry: "I"
        case .retake: "F"
        case .cancel: "Esc"
        case .confirm: "Return"
        }
    }
    var key: Int {
        switch self {
        case .hold: kVK_Space
        case .toggle: kVK_ANSI_D
        case .handsFree: kVK_ANSI_H
        case .command: kVK_ANSI_E
        case .rewrite: kVK_ANSI_R
        case .retry: kVK_ANSI_I
        case .retake: kVK_ANSI_F
        case .cancel: kVK_Escape
        case .confirm: kVK_Return
        }
    }
}
enum Chord: String, CaseIterable {
    case control = "⌃⌥", command = "⌥⌘", shift = "⌃⇧"
    var flags: UInt32 {
        switch self {
        case .control: UInt32(controlKey | optionKey)
        case .command: UInt32(optionKey | cmdKey)
        case .shift: UInt32(controlKey | shiftKey)
        }
    }
}
@MainActor final class Shortcuts {
    static let shared = Shortcuts()
    private var refs: [Action: EventHotKeyRef] = [:]
    private var pressed = Set<Action>()
    var handler: ((Action, Bool) -> Void)?
    private(set) var chord = Chord.control

    private init() {
        var events = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                    MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == 0x4a534932,
                  let action = Action(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            MainActor.assumeIsolated { Shortcuts.shared.receive(action, down) }
            return noErr
        }, 2, &events, nil, nil)
    }
    private func receive(_ action: Action, _ down: Bool) {
        if down {
            guard pressed.insert(action).inserted else { return }
        } else { pressed.remove(action) }
        handler?(action, down)
    }
    func register(_ chord: Chord) -> [Action] {
        refs.values.forEach { UnregisterEventHotKey($0) }
        pressed.removeAll()
        refs.removeAll()
        self.chord = chord
        return Action.allCases.filter { $0 != .cancel && $0 != .confirm && !bind($0) }
    }
    func temporary(_ action: Action, enabled: Bool) -> Bool {
        if !enabled {
            if let ref = refs.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
            pressed.remove(action)
            return true
        }
        return refs[action] != nil || bind(action)
    }
    private func bind(_ action: Action) -> Bool {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x4a534932, id: action.rawValue)
        let flags = action == .cancel ? 0 : chord.flags
        let status = RegisterEventHotKey(UInt32(action.key), flags, id, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs[action] = ref
        return true
    }
}
