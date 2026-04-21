import AppKit

@MainActor
final class AppCoordinator {
    let appState: AppState
    let axMonitor = AXMonitor()
    let grammarEngine: GrammarEngine
    let polishEngine: GrammarEngine
    private let underlineOverlay = UnderlineOverlay()
    private var fixedSentences: Set<String> = []  // sentences already polished, skip on next check

    init(appState: AppState) {
        self.appState = appState
        let ltClient = LanguageToolClient()
        self.grammarEngine = GrammarEngine(
            debounceInterval: appState.debounceInterval,
            checker: { text in try await ltClient.check(text: text) }
        )
        let openRouterKey = ProcessInfo.processInfo.environment["OPENROUTER_API_KEY"] ?? ""
        let polishClient = PolishClient(apiKey: openRouterKey)
        self.polishEngine = GrammarEngine(
            debounceInterval: 3.0,
            checker: { text in try await polishClient.check(text: text) }
        )
        setupBindings()
        setupOverlayCallbacks()
        axMonitor.start()
    }

    private func refreshOverlay() {
        underlineOverlay.update(
            grammarErrors: appState.errors,
            polishErrors: appState.polishErrors,
            element: axMonitor.currentElement
        )
    }

    private func setupBindings() {
        axMonitor.onTextChanged = { [weak self] text in
            guard let self, !self.appState.isPaused, !self.isAppExcluded() else { return }
            self.grammarEngine.textDidChange(text)
            self.polishEngine.textDidChange(text)
        }

        axMonitor.onFocusChanged = { [weak self] appName, hasTextField in
            guard let self else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.appState.currentAppName = appName

                // Check if this app is excluded
                let isExcluded = self.isAppExcluded()
                self.appState.isMonitoring = hasTextField && !isExcluded

                if !hasTextField || isExcluded {
                    await self.grammarEngine.reset()
                    await self.polishEngine.reset()
                    self.appState.errors = []
                    self.appState.polishErrors = []
                    self.fixedSentences.removeAll()
                    self.underlineOverlay.hide()
                }
            }
        }

        Task { [weak self] in
            guard let self else { return }
            await grammarEngine.setOnErrorsChanged { [weak self] allErrors in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    // Filter out user-ignored words, then split by kind
                    let visible = allErrors.filter { !self.appState.isIgnored($0.original) }
                    self.appState.errors = visible.filter { $0.kind == .grammar }
                    self.appState.polishErrors = visible.filter { $0.kind == .polish }
                    self.refreshOverlay()
                }
            }
            await grammarEngine.setOnCheckingChanged { [weak self] isChecking in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    self?.appState.isChecking = isChecking
                }
            }
        }

        Task { [weak self] in
            guard let self else { return }
            await polishEngine.setOnErrorsChanged { [weak self] suggestions in
                guard let self else { return }
                debugLog("[Coordinator] polishEngine returned \(suggestions.count) suggestions")
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    for s in suggestions {
                        debugLog("[Coordinator] polish: '\(s.original.prefix(30))' → '\(s.correction.prefix(30))' offset=\(s.offset) len=\(s.length) kind=\(s.kind)")
                    }
                    // Filter out sentences that user already fixed or ignored
                    let filtered = suggestions.filter {
                        !self.fixedSentences.contains($0.correction) &&
                        !self.fixedSentences.contains($0.original) &&
                        !self.appState.isIgnored($0.original)
                    }
                    self.appState.polishErrors = filtered
                    self.refreshOverlay()
                }
            }
            await polishEngine.setOnCheckingChanged { [weak self] isPolishing in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    self?.appState.isPolishing = isPolishing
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
            self.appState.addToIgnoreList(error.original)  // persist to custom dictionary
            if error.kind == .polish {
                self.fixedSentences.insert(error.original)
                self.appState.polishErrors.removeAll { $0.id == error.id }
            } else {
                self.appState.errors.removeAll { $0.id == error.id }
            }
            self.refreshOverlay()
        }
    }

    private func isAppExcluded() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleID = app.bundleIdentifier else { return false }
        // Exact match or prefix match (covers com.jetbrains.*)
        return appState.excludedBundleIDs.contains(bundleID) ||
               appState.excludedBundleIDs.contains(where: { bundleID.hasPrefix($0) })
    }

    func fixOne(_ error: GrammarError) {
        guard let text = axMonitor.readCurrentText(),
              let element = axMonitor.currentElement else { return }
        _ = TextReplacer.replaceInApp(element: element, currentText: text, error: error)
        if error.kind == .polish {
            // Remember both original and correction so we don't suggest again
            fixedSentences.insert(error.original)
            fixedSentences.insert(error.correction)
            appState.polishErrors.removeAll { $0.id == error.id }
        } else {
            appState.errors.removeAll { $0.id == error.id }
        }
        refreshOverlay()
    }

    func fixAll() {
        guard let text = axMonitor.readCurrentText(),
              let element = axMonitor.currentElement else { return }
        let allErrors = appState.errors + appState.polishErrors
        _ = TextReplacer.replaceAllInApp(element: element, currentText: text, errors: allErrors)
        appState.errors = []
        appState.polishErrors = []
        underlineOverlay.hide()
    }
}
