#if os(macOS)
import AppKit
import Carbon.HIToolbox

/// Registers a system-wide hotkey so dictation can be triggered from any app.
///
/// This uses Carbon's `RegisterEventHotKey`, the standard way to get a global
/// hotkey on macOS. For hold-to-talk (press starts capture, release ends it),
/// you additionally need a `CGEventTap` / `NSEvent` flags monitor to observe
/// key-up, because Carbon hot-key events are edge-triggered on the combo.
///
/// Kept intentionally small; wire `onActivate` to your capture start/stop.
public final class HotKeyManager {

    public var onActivate: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?

    /// Register, e.g., ⌥Space (option+space). `keyCode` is a Carbon virtual key.
    public func register(keyCode: UInt32 = UInt32(kVK_Space),
                         modifiers: UInt32 = UInt32(optionKey)) {
        var hotKeyID = EventHotKeyID(signature: OSType(0x464C5657 /* "FLVW" */), id: 1)
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))

        let handler: EventHandlerUPP = { _, _, userData in
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData!).takeUnretainedValue()
            manager.onActivate?()
            return noErr
        }

        InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType,
                            Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        RegisterEventHotKey(keyCode, modifiers, hotKeyID,
                            GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    public func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
        hotKeyRef = nil
        eventHandler = nil
    }

    deinit { unregister() }
}
#endif
