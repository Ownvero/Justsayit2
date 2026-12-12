@MainActor enum CaptureLock {
    private static var active = false
    static func acquire() -> Bool {
        guard !active else { return false }
        active = true
        return true
    }
    static func release() { active = false }
}
