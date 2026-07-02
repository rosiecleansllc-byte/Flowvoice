#if os(macOS)
import AppKit
import ApplicationServices

/// Injects text into the frontmost app using a layered fallback strategy —
/// the robust approach used by open-source dictation apps:
///
///   1. Accessibility API  — set the focused element's value directly.
///   2. Clipboard + paste  — put text on the pasteboard, synthesize ⌘V.
///   3. Keystroke synthesis — type each character with CGEvent.
///
/// Requires Accessibility permission (System Settings → Privacy & Security →
/// Accessibility). Call `ensureAccessibilityPermission()` on first run.
public struct TextInjector {

    public init() {}

    @discardableResult
    public func inject(_ text: String) -> Bool {
        guard !text.isEmpty else { return true }
        if injectViaAccessibility(text) { return true }
        if injectViaPaste(text) { return true }
        injectViaKeystrokes(text)
        return true
    }

    // MARK: 1. Accessibility (AXUIElement)

    private func injectViaAccessibility(_ text: String) -> Bool {
        let system = AXUIElementCreateSystemWide()
        var focused: AnyObject?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let element = focused else { return false }
        let axElement = element as! AXUIElement

        // Prefer inserting at the caret by replacing the selected text range;
        // fall back to appending to the whole value.
        if AXUIElementSetAttributeValue(axElement, kAXSelectedTextAttribute as CFString, text as CFString) == .success {
            return true
        }
        var existing: AnyObject?
        if AXUIElementCopyAttributeValue(axElement, kAXValueAttribute as CFString, &existing) == .success,
           let current = existing as? String {
            let combined = current + text
            return AXUIElementSetAttributeValue(axElement, kAXValueAttribute as CFString, combined as CFString) == .success
        }
        return false
    }

    // MARK: 2. Clipboard + ⌘V

    private func injectViaPaste(_ text: String) -> Bool {
        let pasteboard = NSPasteboard.general
        let previous = pasteboard.string(forType: .string)
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        guard let source = CGEventSource(stateID: .combinedSessionState) else { return false }
        let v: CGKeyCode = 0x09 // 'v'
        let down = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)

        // Restore the user's clipboard shortly after the paste lands.
        if let previous {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                pasteboard.clearContents()
                pasteboard.setString(previous, forType: .string)
            }
        }
        return true
    }

    // MARK: 3. Keystroke synthesis

    private func injectViaKeystrokes(_ text: String) {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
        for scalar in text.unicodeScalars {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)
            var unichar = UniChar(scalar.value & 0xFFFF)
            event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &unichar)
            event?.post(tap: .cghidEventTap)

            let eventUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
            eventUp?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &unichar)
            eventUp?.post(tap: .cghidEventTap)
        }
    }

    // MARK: Permission

    /// Prompts for Accessibility permission if not already granted.
    @discardableResult
    public static func ensureAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
}
#endif
