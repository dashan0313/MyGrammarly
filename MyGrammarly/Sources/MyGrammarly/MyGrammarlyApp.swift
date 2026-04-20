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
            Text("Settings placeholder")
                .frame(width: 300, height: 200)
        }
    }

    init() {
        let state = AppState()
        _appState = State(initialValue: state)
        _coordinator = State(initialValue: AppCoordinator(appState: state))
    }
}
