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
            Text("Settings placeholder")
                .frame(width: 300, height: 200)
        }
    }
}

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
