import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var state = appState

        Form {
            Section("General") {
                Toggle("Launch at login", isOn: $state.launchAtLogin)
            }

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

            Section("Custom Dictionary") {
                if state.ignoredWords.isEmpty {
                    Text("No ignored words yet")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                } else {
                    ForEach(state.ignoredWords.sorted(), id: \.self) { word in
                        HStack {
                            Text(word)
                            Spacer()
                            Button("Remove") {
                                state.ignoredWords.remove(word)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.red)
                            .font(.caption)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 400, height: 480)
    }
}
