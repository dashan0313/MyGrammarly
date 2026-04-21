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
        // Try targeted replacement first (preserves formatting)
        if replaceRange(element: element, offset: error.offset, length: error.length, replacement: error.correction) {
            return true
        }
        // Fallback: clipboard-based targeted replacement
        return replaceRangeViaClipboard(element: element, offset: error.offset, length: error.length, replacement: error.correction)
    }

    @discardableResult
    static func replaceAllInApp(element: AXUIElement, currentText: String, errors: [GrammarError]) -> Bool {
        // Apply from end to start so earlier offsets stay valid
        let sorted = errors.sorted { $0.offset > $1.offset }
        var success = true
        for error in sorted {
            if !replaceInApp(element: element, currentText: currentText, error: error) {
                success = false
            }
        }
        return success
    }

    // MARK: - Private: targeted range replacement via AX

    private static func replaceRange(element: AXUIElement, offset: Int, length: Int, replacement: String) -> Bool {
        // Step 1: Select the error text range
        var cfRange = CFRange(location: offset, length: length)
        guard let rangeValue = AXValueCreate(.cfRange, &cfRange) else { return false }
        let selectResult = AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, rangeValue)
        guard selectResult == .success else {
            debugLog("[TextReplacer] setSelectedTextRange failed: \(selectResult.rawValue)")
            return false
        }

        // Step 2: Replace selected text (preserves surrounding formatting)
        let replaceResult = AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, replacement as CFTypeRef)
        guard replaceResult == .success else {
            debugLog("[TextReplacer] setSelectedText failed: \(replaceResult.rawValue)")
            return false
        }

        return true
    }

    // MARK: - Private: clipboard fallback for single range

    private static func replaceRangeViaClipboard(element: AXUIElement, offset: Int, length: Int, replacement: String) -> Bool {
        // Select the range via AX
        var cfRange = CFRange(location: offset, length: length)
        guard let rangeValue = AXValueCreate(.cfRange, &cfRange) else { return false }
        let selectResult = AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, rangeValue)
        guard selectResult == .success else { return false }

        // Paste replacement via clipboard
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)
        pasteboard.clearContents()
        pasteboard.setString(replacement, forType: .string)

        usleep(50_000) // 50ms for selection to settle
        simulateKeyPress(virtualKey: 0x09, flags: .maskCommand) // Cmd+V

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            pasteboard.clearContents()
            if let saved { pasteboard.setString(saved, forType: .string) }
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
