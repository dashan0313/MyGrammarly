import SwiftUI

@main
struct MyGrammarlyApp: App {
    @State private var appState: AppState
    @State private var coordinator: AppCoordinator

    var body: some Scene {
        MenuBarExtra {
            ErrorListView(
                onFixOne: { error in coordinator.fixOne(error) },
                onFixAll: { coordinator.fixAll() }
            )
            .environment(appState)
        } label: {
            HStack(spacing: 1) {
                Text("\u{26F0}\u{FE0F}")
                    .font(.system(size: 14))
                if appState.errorCount > 0 {
                    Text("\(appState.errorCount)")
                        .font(.system(size: 9, weight: .bold))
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
