import Carbon.HIToolbox

/// Control-Option-N from anywhere. Uses the system's own shortcut service, which needs no permission.
final class Hotkey {
    private var key: EventHotKeyRef?
    private static var run: () -> Void = {}
    init(_ run: @escaping () -> Void) {
        Self.run = run
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in Hotkey.run(); return noErr }, 1, &kind, nil, nil)
    }
    /// False when another app already owns the shortcut.
    @discardableResult func set(_ on: Bool) -> Bool {
        if let key { UnregisterEventHotKey(key); self.key = nil }
        guard on else { return true }
        return RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4E4F5443, id: 1), GetApplicationEventTarget(), 0, &key) == noErr
    }
}
