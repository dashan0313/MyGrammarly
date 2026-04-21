import Foundation

@MainActor
final class AppCoordinator {
    let appState: AppState
    let axMonitor = AXMonitor()
    let grammarEngine: GrammarEngine
    private let underlineOverlay = UnderlineOverlay()

    init(appState: AppState) {
        self.appState = appState
        let ltClient = LanguageToolClient()
        self.grammarEngine = GrammarEngine(
            debounceInterval: appState.debounceInterval,
            checker: { text in try await ltClient.check(text: text) }
        )
        setupBindings()
        setupOverlayCallbacks()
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
                    self.underlineOverlay.hide()
                }
            }
        }

        Task { [weak self] in
            guard let self else { return }
            await grammarEngine.setOnErrorsChanged { [weak self] errors in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.appState.errors = errors
                    self.underlineOverlay.update(
                        errors: errors,
                        element: self.axMonitor.currentElement
                    )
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

    private func setupOverlayCallbacks() {
        underlineOverlay.onFix = { [weak self] error in
            self?.fixOne(error)
        }
        underlineOverlay.onIgnore = { [weak self] error in
            guard let self else { return }
            // Remove from current errors without replacing text
            self.appState.errors.removeAll { $0.id == error.id }
            self.underlineOverlay.update(errors: self.appState.errors, element: self.axMonitor.currentElement)
        }
    }

    func fixOne(_ error: GrammarError) {
        guard let text = axMonitor.readCurrentText(),
              let element = axMonitor.currentElement else { return }
        _ = TextReplacer.replaceInApp(element: element, currentText: text, error: error)
        appState.errors.removeAll { $0.id == error.id }
        underlineOverlay.update(errors: appState.errors, element: axMonitor.currentElement)
    }

    func fixAll() {
        guard let text = axMonitor.readCurrentText(),
              let element = axMonitor.currentElement else { return }
        _ = TextReplacer.replaceAllInApp(element: element, currentText: text, errors: appState.errors)
        appState.errors = []
        underlineOverlay.hide()
    }
}
