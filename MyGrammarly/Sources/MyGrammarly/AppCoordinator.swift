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
            self.grammarEngine.textDidChange(text)
        }

        axMonitor.onFocusChanged = { [weak self] appName, hasTextField in
            guard let self else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.appState.currentAppName = appName
                self.appState.isMonitoring = hasTextField
                if !hasTextField {
                    await self.grammarEngine.reset()
                    self.appState.errors = []
                }
            }
        }

        Task { [weak self] in
            guard let self else { return }
            await grammarEngine.setOnErrorsChanged { [weak self] errors in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    self?.appState.errors = errors
                }
            }
            await grammarEngine.setOnCheckingChanged { [weak self] isChecking in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    self?.appState.isChecking = isChecking
                }
            }
        }
    }

    func fixOne(_ error: GrammarError) {
        guard let text = axMonitor.readCurrentText(),
              let element = axMonitor.currentElement else { return }
        _ = TextReplacer.replaceInApp(element: element, currentText: text, error: error)
        appState.errors.removeAll { $0.id == error.id }
    }

    func fixAll() {
        guard let text = axMonitor.readCurrentText(),
              let element = axMonitor.currentElement else { return }
        _ = TextReplacer.replaceAllInApp(element: element, currentText: text, errors: appState.errors)
        appState.errors = []
    }
}
