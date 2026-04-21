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
    var excludedBundleIDs: Set<String> = ["com.apple.Terminal", "com.apple.dt.Xcode"]

    var menuBarIcon: String {
        if isPaused || !isMonitoring { return "minus.circle" }
        if isChecking || isPolishing { return "ellipsis.circle" }
        if errors.isEmpty && polishErrors.isEmpty { return "checkmark.circle" }
        return "exclamationmark.circle.fill"
    }

    var errorCount: Int { errors.count + polishErrors.count }
}
