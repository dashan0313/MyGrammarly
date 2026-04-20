import ApplicationServices
import AppKit

struct TextReplacer {
    // MARK: - Pure transformation (testable)

    static func applyFix(to text: String, error: GrammarError) -> String {
        guard
            let startIndex = text.index(text.startIndex, offsetBy: error.offset, limitedBy: text.endIndex),
            let endIndex = text.index(startIndex, offsetBy: error.length, limitedBy: text.endIndex)
        else {
            return text
        }
        return text.replacingCharacters(in: startIndex..<endIndex, with: error.correction)
    }

    static func applyAllFixes(to text: String, errors: [GrammarError]) -> String {
        // Apply from end to start so earlier offsets remain valid
        let sorted = errors.sorted { $0.offset > $1.offset }
        return sorted.reduce(text) { applyFix(to: $0, error: $1) }
    }

    // MARK: - System integration (AX API + clipboard fallback)

    @discardableResult
    static func replaceInApp(element: AXUIElement, currentText: String, error: GrammarError) -> Bool {
        let newText = applyFix(to: currentText, error: error)
        if setAXValue(element: element, text: newText) { return true }
        return replaceViaClipboard(element: element, newText: newText)
    }

    @discardableResult
    static func replaceAllInApp(element: AXUIElement, currentText: String, errors: [GrammarError]) -> Bool {
        let newText = applyAllFixes(to: currentText, errors: errors)
        if setAXValue(element: element, text: newText) { return true }
        return replaceViaClipboard(element: element, newText: newText)
    }

    // MARK: - Private helpers

    private static func setAXValue(element: AXUIElement, text: String) -> Bool {
        AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, text as CFTypeRef) == .success
    }

    private static func replaceViaClipboard(element: AXUIElement, newText: String) -> Bool {
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)

        pasteboard.clearContents()
        pasteboard.setString(newText, forType: .string)

        simulateKeyPress(virtualKey: 0x00, flags: .maskCommand) // Cmd+A
        simulateKeyPress(virtualKey: 0x09, flags: .maskCommand) // Cmd+V

        // Restore previous clipboard after a brief delay so paste completes first
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            pasteboard.clearContents()
            if let saved {
                pasteboard.setString(saved, forType: .string)
            }
        }
        return true
    }

    private static func simulateKeyPress(virtualKey: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: true),
            let keyUp   = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: false)
        else { return }
        keyDown.flags = flags
        keyUp.flags   = flags
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
