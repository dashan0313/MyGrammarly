import SwiftUI

struct ErrorListView: View {
    @Environment(AppState.self) private var appState
    let onFixOne: (GrammarError) -> Void
    let onFixAll: () -> Void

    private var allErrors: [GrammarError] {
        appState.errors + appState.polishErrors
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading) {
                    Text("MyGrammarly").font(.headline)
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

            if appState.isChecking || appState.isPolishing {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Checking...").font(.caption).foregroundStyle(.secondary)
                }
                .padding()
            }

            if allErrors.isEmpty && !appState.isChecking && !appState.isPolishing {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.largeTitle)
                        .foregroundStyle(.green)
                    Text("No errors found")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
            } else if !allErrors.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(allErrors) { error in
                            ErrorRowView(error: error) { onFixOne(error) }
                                .padding(.horizontal, 12)
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 300)

                Divider()

                Button("Fix All (\(allErrors.count))") { onFixAll() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .padding(8)
            }
            Divider()
                .padding(.top, 4)

            Button("Quit MyGrammarly") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .font(.caption)
            .padding(.vertical, 6)
        }
        .frame(width: 320)
    }
}
