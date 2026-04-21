import ServiceManagement
import SwiftUI

@Observable
final class AppState {
    var errors: [GrammarError] = []
    var polishErrors: [GrammarError] = []
    var isChecking = false
    var isPolishing = false
    var isPaused = false
    var isMonitoring = false
    var currentAppName: String = ""

    var ollamaBaseURL: String = "http://localhost:11434"
    var modelName: String = "gemma3:12b"
    var debounceInterval: Double = 0.5

    // MARK: - Launch at Login

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                debugLog("Launch at login error: \(error)")
            }
        }
    }

    // MARK: - Custom Dictionary (Ignored Words)

    private static let ignoredWordsKey = "ignoredWords"

    var ignoredWords: Set<String> = [] {
        didSet { saveIgnoredWords() }
    }

    func loadIgnoredWords() {
        if let saved = UserDefaults.standard.stringArray(forKey: Self.ignoredWordsKey) {
            ignoredWords = Set(saved)
        }
    }

    func saveIgnoredWords() {
        UserDefaults.standard.set(Array(ignoredWords), forKey: Self.ignoredWordsKey)
    }

    func isIgnored(_ word: String) -> Bool {
        ignoredWords.contains(word.lowercased())
    }

    func addToIgnoreList(_ word: String) {
        ignoredWords.insert(word.lowercased())
    }

    // MARK: - Init

    init() {
        loadIgnoredWords()
    }
    var excludedBundleIDs: Set<String> = [
        // Terminals
        "com.apple.Terminal",
        "net.kovidgoyal.kitty",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.tabbyml.tabby",
        // IDEs & code editors
        "com.apple.dt.Xcode",
        "com.jetbrains.intellij",
        "com.jetbrains.intellij.ce",
        "com.jetbrains.WebStorm",
        "com.jetbrains.pycharm",
        "com.jetbrains.CLion",
        "com.jetbrains.goland",
        "com.jetbrains.rider",
        "com.jetbrains.rubymine",
        "com.jetbrains.PhpStorm",
        "com.jetbrains.datagrip",
        "com.microsoft.VSCode",
        "com.sublimetext.4",
        "com.panic.Nova",
        "com.todesktop.230313mzl4w4u92",  // Cursor
    ]

    var menuBarIcon: String {
        if isPaused || !isMonitoring { return "circle.dashed" }
        if isChecking || isPolishing { return "circle.dotted.circle" }
        if errors.isEmpty && polishErrors.isEmpty { return "checkmark.circle" }
        return "exclamationmark.circle"
    }

    var errorCount: Int { errors.count + polishErrors.count }
}
