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
    /// False when another app keeps the shortcut to itself. It's still asked for, so it starts working once that app quits.
    func set(_ on: Bool) -> Bool {
        guard on else { letGo(); return true }
        let free = claim(kEventHotKeyExclusive) // macOS only admits it's taken when asked for it exclusively
        return claim(kEventHotKeyNoOptions) && free // then share it, so other apps that use it keep working
    }
    private func letGo() { if let key { UnregisterEventHotKey(key); self.key = nil } }
    private func claim(_ how: Int) -> Bool {
        letGo()
        return RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4E4F5443, id: 1), GetApplicationEventTarget(), OptionBits(how), &key) == noErr
    }
}
