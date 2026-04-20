# MyGrammarly Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a macOS MenuBar app that monitors text input in any application via Accessibility API, checks grammar with a local Ollama model, and offers one-click fixes through a dropdown panel.

**Architecture:** Four modules — AXMonitor (Accessibility API listener), GrammarEngine (debounce + diff + orchestration), OllamaClient (HTTP to local Ollama), UILayer (MenuBar + popover). SwiftUI app with AppKit integration for system-level features.

**Tech Stack:** Swift, SwiftUI, AppKit (NSStatusItem, NSPopover), ApplicationServices (AXUIElement), URLSession, Xcode project (no SPM dependencies)

---

## File Structure

```
MyGrammarly/
├── MyGrammarly/
│   ├── MyGrammarlyApp.swift              # App entry, MenuBar setup
│   ├── AppState.swift                     # @Observable shared state
│   ├── Models/
│   │   └── GrammarError.swift            # Error data model
│   ├── Services/
│   │   ├── AXMonitor.swift               # Accessibility monitoring
│   │   ├── GrammarEngine.swift           # Debounce, diff, orchestration
│   │   ├── OllamaClient.swift            # HTTP client for Ollama
│   │   └── TextReplacer.swift            # AX SetValue + Cmd+V fallback
│   ├── Views/
│   │   ├── MenuBarView.swift             # NSStatusItem + NSPopover host
│   │   ├── ErrorListView.swift           # Error list in popover
│   │   ├── ErrorRowView.swift            # Single error row
│   │   └── SettingsView.swift            # Settings panel
│   ├── Resources/
│   │   └── Assets.xcassets               # MenuBar icons
│   └── Info.plist                         # NSAccessibility usage description
├── MyGrammarlyTests/
│   ├── GrammarErrorTests.swift
│   ├── OllamaClientTests.swift
│   ├── GrammarEngineTests.swift
│   └── TextReplacerTests.swift
└── MyGrammarly.xcodeproj
```

---

## Task 1: Xcode Project Scaffold + App Entry

**Files:**
- Create: `MyGrammarly/MyGrammarly/MyGrammarlyApp.swift`
- Create: `MyGrammarly/MyGrammarly/AppState.swift`
- Create: `MyGrammarly/MyGrammarly/Info.plist`
- Create: Xcode project via `xcodebuild` or manual setup

- [ ] **Step 1: Create Xcode project**

Create a new macOS App project with SwiftUI lifecycle. The app must be a MenuBar-only accessory app (no Dock icon, no main window).

```swift
// MyGrammarlyApp.swift
import SwiftUI

@main
struct MyGrammarlyApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        MenuBarExtra {
            ContentView()
                .environment(appState)
        } label: {
            Image(systemName: appState.menuBarIcon)
        }

        Settings {
            SettingsView()
                .environment(appState)
        }
    }
}
```

- [ ] **Step 2: Create AppState**

```swift
// AppState.swift
import SwiftUI

@Observable
final class AppState {
    // MARK: - State
    var errors: [GrammarError] = []
    var isChecking = false
    var isPaused = false
    var isMonitoring = false
    var currentAppName: String = ""

    // MARK: - Settings
    var ollamaBaseURL: String = "http://localhost:11434"
    var modelName: String = "gemma3:12b"
    var debounceInterval: Double = 0.5
    var excludedBundleIDs: Set<String> = ["com.apple.Terminal", "com.apple.dt.Xcode"]

    var menuBarIcon: String {
        if isPaused || !isMonitoring { return "minus.circle" }
        if isChecking { return "ellipsis.circle" }
        if errors.isEmpty { return "checkmark.circle" }
        return "exclamationmark.circle.fill"
    }

    var errorCount: Int { errors.count }
}
```

- [ ] **Step 3: Create a placeholder ContentView**

```swift
// Create a temporary ContentView.swift
import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack {
            Text("MyGrammarly")
                .font(.headline)
            Text("Errors: \(appState.errorCount)")
        }
        .padding()
        .frame(width: 320)
    }
}
```

- [ ] **Step 4: Configure Info.plist**

Add `NSAccessibilityUsageDescription` key:
```
"MyGrammarly needs Accessibility access to monitor text input and apply corrections in other applications."
```

Set `LSUIElement` to `true` (app is agent, no Dock icon).

Disable App Sandbox: set `com.apple.security.app-sandbox` to `false`.

- [ ] **Step 5: Build and run**

Run: `xcodebuild -project MyGrammarly.xcodeproj -scheme MyGrammarly build`
Expected: App builds, MenuBar icon appears (minus.circle), clicking shows "MyGrammarly / Errors: 0".

- [ ] **Step 6: Commit**

```bash
git add MyGrammarly/
git commit -m "feat: scaffold Xcode project with MenuBar app entry and AppState"
```

---

## Task 2: GrammarError Model + OllamaClient

**Files:**
- Create: `MyGrammarly/MyGrammarly/Models/GrammarError.swift`
- Create: `MyGrammarly/MyGrammarly/Services/OllamaClient.swift`
- Create: `MyGrammarly/MyGrammarlyTests/GrammarErrorTests.swift`
- Create: `MyGrammarly/MyGrammarlyTests/OllamaClientTests.swift`

- [ ] **Step 1: Write GrammarError model test**

```swift
// GrammarErrorTests.swift
import Testing
@testable import MyGrammarly

struct GrammarErrorTests {
    @Test func decodesFromJSON() throws {
        let json = """
        {"original":"buyed","correction":"bought","reason":"Irregular past tense","offset":20,"length":5}
        """
        let error = try JSONDecoder().decode(GrammarError.self, from: Data(json.utf8))
        #expect(error.original == "buyed")
        #expect(error.correction == "bought")
        #expect(error.reason == "Irregular past tense")
        #expect(error.offset == 20)
        #expect(error.length == 5)
    }

    @Test func decodesEmptyArray() throws {
        let json = "[]"
        let errors = try JSONDecoder().decode([GrammarError].self, from: Data(json.utf8))
        #expect(errors.isEmpty)
    }

    @Test func identifiableById() {
        let a = GrammarError(original: "buyed", correction: "bought", reason: "test", offset: 0, length: 5)
        let b = GrammarError(original: "buyed", correction: "bought", reason: "test", offset: 10, length: 5)
        #expect(a.id != b.id)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodebuild test -project MyGrammarly.xcodeproj -scheme MyGrammarly -destination 'platform=macOS'`
Expected: FAIL — `GrammarError` not defined.

- [ ] **Step 3: Implement GrammarError**

```swift
// GrammarError.swift
import Foundation

struct GrammarError: Codable, Identifiable, Equatable, Sendable {
    let original: String
    let correction: String
    let reason: String
    let offset: Int
    let length: Int

    var id: String { "\(offset):\(length):\(original)" }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `xcodebuild test -project MyGrammarly.xcodeproj -scheme MyGrammarly -destination 'platform=macOS'`
Expected: All GrammarError tests PASS.

- [ ] **Step 5: Write OllamaClient test**

```swift
// OllamaClientTests.swift
import Testing
@testable import MyGrammarly

struct OllamaClientTests {
    @Test func parsesValidResponse() throws {
        let responseBody = """
        {"model":"gemma3:12b","response":"[{\\"original\\":\\"buyed\\",\\"correction\\":\\"bought\\",\\"reason\\":\\"Irregular past tense\\",\\"offset\\":5,\\"length\\":5}]","done":true}
        """
        let errors = try OllamaClient.parseResponse(data: Data(responseBody.utf8))
        #expect(errors.count == 1)
        #expect(errors[0].original == "buyed")
        #expect(errors[0].correction == "bought")
    }

    @Test func parsesEmptyErrorList() throws {
        let responseBody = """
        {"model":"gemma3:12b","response":"[]","done":true}
        """
        let errors = try OllamaClient.parseResponse(data: Data(responseBody.utf8))
        #expect(errors.isEmpty)
    }

    @Test func handlesMarkdownWrappedJSON() throws {
        let responseBody = """
        {"model":"gemma3:12b","response":"```json\\n[{\\"original\\":\\"teh\\",\\"correction\\":\\"the\\",\\"reason\\":\\"Typo\\",\\"offset\\":0,\\"length\\":3}]\\n```","done":true}
        """
        let errors = try OllamaClient.parseResponse(data: Data(responseBody.utf8))
        #expect(errors.count == 1)
        #expect(errors[0].original == "teh")
    }

    @Test func throwsOnMalformedJSON() {
        let responseBody = """
        {"model":"gemma3:12b","response":"this is not json","done":true}
        """
        #expect(throws: OllamaClientError.self) {
            try OllamaClient.parseResponse(data: Data(responseBody.utf8))
        }
    }

    @Test func buildPromptIncludesText() {
        let request = OllamaClient.buildRequest(text: "I has went", baseURL: "http://localhost:11434", model: "gemma3:12b")
        let body = String(data: request.httpBody!, encoding: .utf8)!
        #expect(body.contains("I has went"))
        #expect(body.contains("gemma3:12b"))
        #expect(request.url?.absoluteString == "http://localhost:11434/api/generate")
    }
}
```

- [ ] **Step 6: Run test to verify it fails**

Expected: FAIL — `OllamaClient` not defined.

- [ ] **Step 7: Implement OllamaClient**

```swift
// OllamaClient.swift
import Foundation

enum OllamaClientError: Error, LocalizedError {
    case connectionFailed(String)
    case invalidResponse
    case jsonParseError(String)

    var errorDescription: String? {
        switch self {
        case .connectionFailed(let msg): return "Cannot connect to Ollama: \(msg)"
        case .invalidResponse: return "Invalid response from Ollama"
        case .jsonParseError(let msg): return "Failed to parse grammar check result: \(msg)"
        }
    }
}

struct OllamaClient: Sendable {
    let baseURL: String
    let model: String

    private static let systemPrompt = """
    You are a strict English grammar and spelling checker.
    Check the following text and return ONLY a JSON array of errors.
    Each error object has these fields:
    - "original": the exact wrong text as it appears
    - "correction": the corrected text
    - "reason": brief explanation (under 10 words)
    - "offset": character offset from start of text
    - "length": character length of the error

    If no errors found, return [].
    Do not include any text outside the JSON array.
    """

    func check(text: String) async throws -> [GrammarError] {
        let request = Self.buildRequest(text: text, baseURL: baseURL, model: model)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw OllamaClientError.invalidResponse
        }
        return try Self.parseResponse(data: data)
    }

    static func buildRequest(text: String, baseURL: String, model: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "\(baseURL)/api/generate")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30

        let body: [String: Any] = [
            "model": model,
            "system": systemPrompt,
            "prompt": text,
            "stream": false
        ]
        request.httpBody = try! JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func parseResponse(data: Data) throws -> [GrammarError] {
        struct OllamaResponse: Decodable {
            let response: String
        }

        let ollamaResponse = try JSONDecoder().decode(OllamaResponse.self, from: data)
        var jsonString = ollamaResponse.response.trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip markdown code fence if present
        if jsonString.hasPrefix("```") {
            let lines = jsonString.components(separatedBy: "\n")
            let stripped = lines.dropFirst().dropLast().joined(separator: "\n")
            jsonString = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard let jsonData = jsonString.data(using: .utf8) else {
            throw OllamaClientError.jsonParseError("Could not encode response as UTF-8")
        }

        do {
            return try JSONDecoder().decode([GrammarError].self, from: jsonData)
        } catch {
            throw OllamaClientError.jsonParseError(error.localizedDescription)
        }
    }
}
```

- [ ] **Step 8: Run tests to verify they pass**

Expected: All OllamaClient + GrammarError tests PASS.

- [ ] **Step 9: Commit**

```bash
git add MyGrammarly/MyGrammarly/Models/ MyGrammarly/MyGrammarly/Services/OllamaClient.swift MyGrammarly/MyGrammarlyTests/
git commit -m "feat: add GrammarError model and OllamaClient with JSON parsing"
```

---

## Task 3: GrammarEngine (Debounce + Diff + Orchestration)

**Files:**
- Create: `MyGrammarly/MyGrammarly/Services/GrammarEngine.swift`
- Create: `MyGrammarly/MyGrammarlyTests/GrammarEngineTests.swift`

- [ ] **Step 1: Write GrammarEngine tests**

```swift
// GrammarEngineTests.swift
import Testing
@testable import MyGrammarly

struct GrammarEngineTests {
    @Test func skipsCheckWhenTextUnchanged() async {
        var checkCount = 0
        let engine = GrammarEngine(
            debounceInterval: 0.01,
            checker: { _ in checkCount += 1; return [] }
        )
        await engine.textDidChange("hello world")
        try? await Task.sleep(for: .milliseconds(50))
        await engine.textDidChange("hello world")
        try? await Task.sleep(for: .milliseconds(50))
        #expect(checkCount == 1)
    }

    @Test func checksWhenTextChanges() async {
        var checkCount = 0
        let engine = GrammarEngine(
            debounceInterval: 0.01,
            checker: { _ in checkCount += 1; return [] }
        )
        await engine.textDidChange("hello")
        try? await Task.sleep(for: .milliseconds(50))
        await engine.textDidChange("hello world")
        try? await Task.sleep(for: .milliseconds(50))
        #expect(checkCount == 2)
    }

    @Test func debouncesCalls() async {
        var checkCount = 0
        let engine = GrammarEngine(
            debounceInterval: 0.1,
            checker: { _ in checkCount += 1; return [] }
        )
        // Rapid fire — only last one should trigger
        await engine.textDidChange("a")
        await engine.textDidChange("ab")
        await engine.textDidChange("abc")
        try? await Task.sleep(for: .milliseconds(200))
        #expect(checkCount == 1)
    }

    @Test func updatesErrorsOnResult() async {
        let fakeErrors = [
            GrammarError(original: "teh", correction: "the", reason: "Typo", offset: 0, length: 3)
        ]
        let engine = GrammarEngine(
            debounceInterval: 0.01,
            checker: { _ in fakeErrors }
        )
        await engine.textDidChange("teh cat")
        try? await Task.sleep(for: .milliseconds(50))
        let errors = await engine.currentErrors
        #expect(errors.count == 1)
        #expect(errors[0].original == "teh")
    }

    @Test func clearsErrorsOnEmptyText() async {
        let engine = GrammarEngine(
            debounceInterval: 0.01,
            checker: { _ in [GrammarError(original: "x", correction: "y", reason: "z", offset: 0, length: 1)] }
        )
        await engine.textDidChange("x test")
        try? await Task.sleep(for: .milliseconds(50))
        await engine.textDidChange("")
        try? await Task.sleep(for: .milliseconds(50))
        let errors = await engine.currentErrors
        #expect(errors.isEmpty)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Expected: FAIL — `GrammarEngine` not defined.

- [ ] **Step 3: Implement GrammarEngine**

```swift
// GrammarEngine.swift
import Foundation

actor GrammarEngine {
    typealias Checker = @Sendable (String) async throws -> [GrammarError]

    private let debounceInterval: TimeInterval
    private let checker: Checker
    private var lastText: String = ""
    private var debounceTask: Task<Void, Never>?
    private(set) var currentErrors: [GrammarError] = []
    private(set) var isChecking: Bool = false

    var onErrorsChanged: (([GrammarError]) -> Void)?
    var onCheckingChanged: ((Bool) -> Void)?

    init(debounceInterval: TimeInterval = 0.5, checker: @escaping Checker) {
        self.debounceInterval = debounceInterval
        self.checker = checker
    }

    func textDidChange(_ text: String) {
        debounceTask?.cancel()

        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lastText = ""
            currentErrors = []
            onErrorsChanged?([])
            return
        }

        let interval = debounceInterval
        debounceTask = Task {
            try? await Task.sleep(for: .seconds(interval))
            guard !Task.isCancelled else { return }
            await runCheck(text: text)
        }
    }

    func reset() {
        debounceTask?.cancel()
        lastText = ""
        currentErrors = []
        isChecking = false
        onErrorsChanged?([])
        onCheckingChanged?(false)
    }

    private func runCheck(text: String) async {
        guard text != lastText else { return }
        lastText = text

        isChecking = true
        onCheckingChanged?(true)

        do {
            let errors = try await checker(text)
            currentErrors = errors
            onErrorsChanged?(errors)
        } catch {
            // Keep previous errors on failure, don't clear
        }

        isChecking = false
        onCheckingChanged?(false)
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Expected: All GrammarEngine tests PASS.

- [ ] **Step 5: Commit**

```bash
git add MyGrammarly/MyGrammarly/Services/GrammarEngine.swift MyGrammarly/MyGrammarlyTests/GrammarEngineTests.swift
git commit -m "feat: add GrammarEngine with debounce, diff detection, and error management"
```

---

## Task 4: AXMonitor (Accessibility Monitoring)

**Files:**
- Create: `MyGrammarly/MyGrammarly/Services/AXMonitor.swift`

Note: AXMonitor is hard to unit test (requires Accessibility permissions + running apps). We test it manually and focus automated tests on the other modules.

- [ ] **Step 1: Implement AXMonitor**

```swift
// AXMonitor.swift
import AppKit
import ApplicationServices

final class AXMonitor {
    var onTextChanged: ((String) -> Void)?
    var onFocusChanged: ((String, Bool) -> Void)? // (appName, hasTextField)

    private var observer: AXObserver?
    private var currentApp: NSRunningApplication?
    private var currentElement: AXUIElement?
    private var isRunning = false

    func start() {
        guard !isRunning else { return }
        isRunning = true

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeAppChanged),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        // Check current app immediately
        if let app = NSWorkspace.shared.frontmostApplication {
            attachToApp(app)
        }
    }

    func stop() {
        isRunning = false
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        detachFromCurrentApp()
    }

    @objc private func activeAppChanged(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        attachToApp(app)
    }

    private func attachToApp(_ app: NSRunningApplication) {
        detachFromCurrentApp()
        currentApp = app
        let pid = app.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)
        let appName = app.localizedName ?? "Unknown"

        // Create observer for this app
        var obs: AXObserver?
        let callbackPtr = Unmanaged.passUnretained(self).toOpaque()
        guard AXObserverCreate(pid, axCallback, &obs) == .success, let observer = obs else {
            onFocusChanged?(appName, false)
            return
        }
        self.observer = observer

        // Watch for focus changes within the app
        AXObserverAddNotification(observer, appElement, kAXFocusedUIElementChangedNotification as CFString, callbackPtr)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)

        // Check if there's already a focused text field
        checkFocusedElement(in: appElement, appName: appName)
    }

    private func detachFromCurrentApp() {
        if let observer = observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        currentElement = nil
        currentApp = nil
    }

    fileprivate func handleFocusChange(_ element: AXUIElement) {
        let appName = currentApp?.localizedName ?? "Unknown"
        watchTextChanges(on: element, appName: appName)
    }

    private func checkFocusedElement(in appElement: AXUIElement, appName: String) {
        var focusedValue: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focusedValue)
        guard result == .success else {
            onFocusChanged?(appName, false)
            return
        }
        let focused = focusedValue as! AXUIElement
        watchTextChanges(on: focused, appName: appName)
    }

    private func watchTextChanges(on element: AXUIElement, appName: String) {
        // Check if element has a value attribute (i.e., is a text field)
        var roleValue: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleValue)
        let role = roleValue as? String ?? ""

        let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
        guard textRoles.contains(role) else {
            currentElement = nil
            onFocusChanged?(appName, false)
            return
        }

        // Remove old value-changed notification if any
        if let observer = observer, let old = currentElement {
            AXObserverRemoveNotification(observer, old, kAXValueChangedNotification as CFString)
        }

        currentElement = element
        onFocusChanged?(appName, true)

        // Add value-changed notification
        if let observer = observer {
            let callbackPtr = Unmanaged.passUnretained(self).toOpaque()
            AXObserverAddNotification(observer, element, kAXValueChangedNotification as CFString, callbackPtr)
        }

        // Read current text immediately
        readAndEmitText(from: element)
    }

    fileprivate func handleValueChanged(_ element: AXUIElement) {
        readAndEmitText(from: element)
    }

    private func readAndEmitText(from element: AXUIElement) {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)
        guard result == .success, let text = value as? String else { return }
        onTextChanged?(text)
    }

    func readCurrentText() -> String? {
        guard let element = currentElement else { return nil }
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)
        guard result == .success else { return nil }
        return value as? String
    }
}

// C callback for AXObserver
private func axCallback(
    observer: AXObserver,
    element: AXUIElement,
    notification: CFString,
    refcon: UnsafeMutableRawPointer?
) {
    guard let refcon = refcon else { return }
    let monitor = Unmanaged<AXMonitor>.fromOpaque(refcon).takeUnretainedValue()
    let name = notification as String

    if name == kAXFocusedUIElementChangedNotification as String {
        monitor.handleFocusChange(element)
    } else if name == kAXValueChangedNotification as String {
        monitor.handleValueChanged(element)
    }
}
```

- [ ] **Step 2: Manual test**

1. Build and run the app
2. Open TextEdit, type something
3. Add a temporary `print()` in `onTextChanged` callback
4. Verify console shows text changes as you type
5. Switch to Notes, verify it picks up the new app
6. Switch to Terminal (excluded), verify no monitoring

Expected: Text changes logged for TextEdit and Notes, not for Terminal.

- [ ] **Step 3: Commit**

```bash
git add MyGrammarly/MyGrammarly/Services/AXMonitor.swift
git commit -m "feat: add AXMonitor for system-wide text field monitoring via Accessibility API"
```

---

## Task 5: TextReplacer (Fix Errors in Target App)

**Files:**
- Create: `MyGrammarly/MyGrammarly/Services/TextReplacer.swift`
- Create: `MyGrammarly/MyGrammarlyTests/TextReplacerTests.swift`

- [ ] **Step 1: Write TextReplacer tests**

```swift
// TextReplacerTests.swift
import Testing
@testable import MyGrammarly

struct TextReplacerTests {
    @Test func applySingleFix() {
        let text = "I buyed a car"
        let error = GrammarError(original: "buyed", correction: "bought", reason: "test", offset: 2, length: 5)
        let result = TextReplacer.applyFix(to: text, error: error)
        #expect(result == "I bought a car")
    }

    @Test func applyMultipleFixes() {
        let text = "I has buyed stuffs"
        let errors = [
            GrammarError(original: "has", correction: "have", reason: "t", offset: 2, length: 3),
            GrammarError(original: "buyed", correction: "bought", reason: "t", offset: 6, length: 5),
            GrammarError(original: "stuffs", correction: "stuff", reason: "t", offset: 12, length: 6),
        ]
        let result = TextReplacer.applyAllFixes(to: text, errors: errors)
        #expect(result == "I have bought stuff")
    }

    @Test func applyFixesInReverseOrder() {
        // Replacing from end to start preserves offsets
        let text = "teh cat sat on teh mat"
        let errors = [
            GrammarError(original: "teh", correction: "the", reason: "t", offset: 0, length: 3),
            GrammarError(original: "teh", correction: "the", reason: "t", offset: 15, length: 3),
        ]
        let result = TextReplacer.applyAllFixes(to: text, errors: errors)
        #expect(result == "the cat sat on the mat")
    }

    @Test func handlesMismatchedOffsetGracefully() {
        let text = "hello"
        let error = GrammarError(original: "xyz", correction: "abc", reason: "t", offset: 100, length: 3)
        let result = TextReplacer.applyFix(to: text, error: error)
        // Out of bounds — return original unchanged
        #expect(result == "hello")
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Expected: FAIL — `TextReplacer` not defined.

- [ ] **Step 3: Implement TextReplacer**

```swift
// TextReplacer.swift
import AppKit
import ApplicationServices

struct TextReplacer {
    // MARK: - Pure text transformation (testable)

    static func applyFix(to text: String, error: GrammarError) -> String {
        let start = text.index(text.startIndex, offsetBy: error.offset, limitedBy: text.endIndex)
        let end = text.index(text.startIndex, offsetBy: error.offset + error.length, limitedBy: text.endIndex)
        guard let start, let end, end <= text.endIndex else { return text }
        return text.replacingCharacters(in: start..<end, with: error.correction)
    }

    static func applyAllFixes(to text: String, errors: [GrammarError]) -> String {
        // Sort by offset descending — replace from end to preserve earlier offsets
        let sorted = errors.sorted { $0.offset > $1.offset }
        var result = text
        for error in sorted {
            result = applyFix(to: result, error: error)
        }
        return result
    }

    // MARK: - System integration (writes to target app)

    static func replaceInApp(element: AXUIElement, currentText: String, error: GrammarError) -> Bool {
        let newText = applyFix(to: currentText, error: error)
        return setTextViaAX(element: element, text: newText)
    }

    static func replaceAllInApp(element: AXUIElement, currentText: String, errors: [GrammarError]) -> Bool {
        let newText = applyAllFixes(to: currentText, errors: errors)
        return setTextViaAX(element: element, text: newText)
    }

    private static func setTextViaAX(element: AXUIElement, text: String) -> Bool {
        let result = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, text as CFTypeRef)
        if result == .success { return true }

        // Fallback: clipboard-based replacement
        return replaceViaClipboard(text: text)
    }

    private static func replaceViaClipboard(text: String) -> Bool {
        let pasteboard = NSPasteboard.general
        let oldContents = pasteboard.string(forType: .string)

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        // Simulate Cmd+A then Cmd+V
        simulateKeyPress(key: 0x00, flags: .maskCommand) // Cmd+A
        usleep(50_000) // 50ms
        simulateKeyPress(key: 0x09, flags: .maskCommand) // Cmd+V
        usleep(100_000) // 100ms

        // Restore clipboard
        if let old = oldContents {
            pasteboard.clearContents()
            pasteboard.setString(old, forType: .string)
        }
        return true
    }

    private static func simulateKeyPress(key: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return }
        keyDown.flags = flags
        keyUp.flags = flags
        keyDown.post(tap: .cgSessionEventTap)
        keyUp.post(tap: .cgSessionEventTap)
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Expected: All TextReplacer tests PASS.

- [ ] **Step 5: Commit**

```bash
git add MyGrammarly/MyGrammarly/Services/TextReplacer.swift MyGrammarly/MyGrammarlyTests/TextReplacerTests.swift
git commit -m "feat: add TextReplacer with AX SetValue and clipboard fallback"
```

---

## Task 6: UI — MenuBar + Error List Popover

**Files:**
- Create: `MyGrammarly/MyGrammarly/Views/MenuBarView.swift`
- Create: `MyGrammarly/MyGrammarly/Views/ErrorListView.swift`
- Create: `MyGrammarly/MyGrammarly/Views/ErrorRowView.swift`
- Modify: `MyGrammarly/MyGrammarly/MyGrammarlyApp.swift`

- [ ] **Step 1: Implement ErrorRowView**

```swift
// ErrorRowView.swift
import SwiftUI

struct ErrorRowView: View {
    let error: GrammarError
    let onFix: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(error.original)
                        .strikethrough()
                        .foregroundStyle(.red)
                    Image(systemName: "arrow.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(error.correction)
                        .foregroundStyle(.green)
                        .fontWeight(.medium)
                }
                .font(.body)

                Text(error.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Fix") { onFix() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.vertical, 4)
    }
}
```

- [ ] **Step 2: Implement ErrorListView**

```swift
// ErrorListView.swift
import SwiftUI

struct ErrorListView: View {
    @Environment(AppState.self) private var appState
    let onFixOne: (GrammarError) -> Void
    let onFixAll: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading) {
                    Text("MyGrammarly")
                        .font(.headline)
                    Text(appState.currentAppName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(appState.isPaused ? "Resume" : "Pause") {
                    appState.isPaused.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            if appState.isChecking {
                HStack {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
            } else if appState.errors.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.largeTitle)
                        .foregroundStyle(.green)
                    Text("No errors found")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(appState.errors) { error in
                            ErrorRowView(error: error) {
                                onFixOne(error)
                            }
                            .padding(.horizontal, 12)
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 300)

                Divider()

                Button("Fix All (\(appState.errors.count))") { onFixAll() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .padding(8)
            }
        }
        .frame(width: 320)
    }
}
```

- [ ] **Step 3: Update MyGrammarlyApp with full wiring**

```swift
// MyGrammarlyApp.swift
import SwiftUI

@main
struct MyGrammarlyApp: App {
    @State private var appState = AppState()
    @State private var coordinator: AppCoordinator?

    var body: some Scene {
        MenuBarExtra {
            ErrorListView(
                onFixOne: { error in coordinator?.fixOne(error) },
                onFixAll: { coordinator?.fixAll() }
            )
            .environment(appState)
        } label: {
            HStack(spacing: 2) {
                Image(systemName: appState.menuBarIcon)
                if appState.errorCount > 0 {
                    Text("\(appState.errorCount)")
                        .font(.caption2)
                }
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(appState)
        }
    }

    init() {
        let state = AppState()
        _appState = State(initialValue: state)
        _coordinator = State(initialValue: AppCoordinator(appState: state))
    }
}
```

- [ ] **Step 4: Create AppCoordinator to wire everything together**

```swift
// Create new file: AppCoordinator.swift
import Foundation

@MainActor
final class AppCoordinator {
    let appState: AppState
    let axMonitor = AXMonitor()
    let grammarEngine: GrammarEngine

    init(appState: AppState) {
        self.appState = appState

        let client = OllamaClient(baseURL: appState.ollamaBaseURL, model: appState.modelName)
        self.grammarEngine = GrammarEngine(
            debounceInterval: appState.debounceInterval,
            checker: { text in try await client.check(text: text) }
        )

        setupBindings()
        axMonitor.start()
    }

    private func setupBindings() {
        axMonitor.onTextChanged = { [weak self] text in
            guard let self, !self.appState.isPaused else { return }
            Task { await self.grammarEngine.textDidChange(text) }
        }

        axMonitor.onFocusChanged = { [weak self] appName, hasTextField in
            guard let self else { return }
            Task { @MainActor in
                self.appState.currentAppName = appName
                self.appState.isMonitoring = hasTextField
                if !hasTextField {
                    await self.grammarEngine.reset()
                    self.appState.errors = []
                }
            }
        }

        Task {
            await grammarEngine.onErrorsChanged = { [weak self] errors in
                guard let self else { return }
                Task { @MainActor in
                    self.appState.errors = errors
                }
            }

            await grammarEngine.onCheckingChanged = { [weak self] isChecking in
                guard let self else { return }
                Task { @MainActor in
                    self.appState.isChecking = isChecking
                }
            }
        }
    }

    func fixOne(_ error: GrammarError) {
        guard let text = axMonitor.readCurrentText() else { return }
        let newText = TextReplacer.applyFix(to: text, error: error)
        if let element = axMonitor.currentElement {
            _ = TextReplacer.replaceInApp(element: element, currentText: text, error: error)
        }
        appState.errors.removeAll { $0.id == error.id }
    }

    func fixAll() {
        guard let text = axMonitor.readCurrentText() else { return }
        if let element = axMonitor.currentElement {
            _ = TextReplacer.replaceAllInApp(element: element, currentText: text, errors: appState.errors)
        }
        appState.errors = []
    }
}
```

- [ ] **Step 5: Build and run**

Run: `xcodebuild -project MyGrammarly.xcodeproj -scheme MyGrammarly build`
Expected: Builds. MenuBar shows icon. Clicking opens popover with "No errors found".

- [ ] **Step 6: Commit**

```bash
git add MyGrammarly/MyGrammarly/Views/ MyGrammarly/MyGrammarly/AppCoordinator.swift MyGrammarly/MyGrammarly/MyGrammarlyApp.swift
git commit -m "feat: add MenuBar UI with error list popover and AppCoordinator wiring"
```

---

## Task 7: Settings View

**Files:**
- Create: `MyGrammarly/MyGrammarly/Views/SettingsView.swift`

- [ ] **Step 1: Implement SettingsView**

```swift
// SettingsView.swift
import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var state = appState

        Form {
            Section("Ollama") {
                TextField("Base URL", text: $state.ollamaBaseURL)
                TextField("Model", text: $state.modelName)
            }

            Section("Behavior") {
                HStack {
                    Text("Check delay")
                    Slider(value: $state.debounceInterval, in: 0.2...2.0, step: 0.1)
                    Text("\(state.debounceInterval, specifier: "%.1f")s")
                        .monospacedDigit()
                        .frame(width: 30)
                }
            }

            Section("Excluded Apps") {
                Text("Bundle IDs (one per line)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: Binding(
                    get: { state.excludedBundleIDs.sorted().joined(separator: "\n") },
                    set: { state.excludedBundleIDs = Set($0.components(separatedBy: "\n").filter { !$0.isEmpty }) }
                ))
                .font(.system(.body, design: .monospaced))
                .frame(height: 80)
            }
        }
        .formStyle(.grouped)
        .frame(width: 400, height: 320)
    }
}
```

- [ ] **Step 2: Build and verify**

Run: `xcodebuild build`
Open Settings (Cmd+,) from MenuBar. Verify fields editable.

- [ ] **Step 3: Commit**

```bash
git add MyGrammarly/MyGrammarly/Views/SettingsView.swift
git commit -m "feat: add settings view for Ollama config and excluded apps"
```

---

## Task 8: Integration Test — Full End-to-End Manual Verification

- [ ] **Step 1: Start Ollama**

```bash
ollama serve &  # or ensure Ollama.app is running
```

- [ ] **Step 2: Run the app from Xcode**

Build and run MyGrammarly.

- [ ] **Step 3: Grant Accessibility permission**

System Settings → Privacy & Security → Accessibility → enable MyGrammarly.

- [ ] **Step 4: Test in TextEdit**

1. Open TextEdit
2. Type: "I has went to the store and buyed some stuffs"
3. Wait ~1 second
4. Verify: MenuBar icon turns red with badge count
5. Click MenuBar icon
6. Verify: Error list shows errors (buyed→bought, stuffs→stuff, etc.)
7. Click "Fix" on one error → verify text changes in TextEdit
8. Click "Fix All" → verify all remaining errors fixed

- [ ] **Step 5: Test pause/resume**

1. Click "Pause" in popover
2. Type more errors in TextEdit
3. Verify: no checking happens
4. Click "Resume"
5. Verify: checking resumes

- [ ] **Step 6: Test app switching**

1. Switch to Notes → verify monitoring picks up
2. Switch to Terminal (excluded) → verify monitoring stops
3. Switch back to TextEdit → verify monitoring resumes

- [ ] **Step 7: Commit final state**

```bash
git add -A
git commit -m "feat: MyGrammarly v1 — system-wide grammar checking with local Ollama"
```

---

## Task Summary

| Task | Description | Estimated |
|------|-------------|-----------|
| 1 | Xcode scaffold + app entry | 10 min |
| 2 | GrammarError model + OllamaClient | 15 min |
| 3 | GrammarEngine (debounce/diff) | 10 min |
| 4 | AXMonitor (Accessibility) | 15 min |
| 5 | TextReplacer (fix errors) | 10 min |
| 6 | UI + AppCoordinator wiring | 15 min |
| 7 | Settings view | 5 min |
| 8 | End-to-end manual test | 10 min |
