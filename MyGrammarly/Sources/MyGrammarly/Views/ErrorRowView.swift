import SwiftUI

struct ErrorRowView: View {
    let error: GrammarError
    let onFix: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(error.original)
                        .strikethrough()
                        .foregroundStyle(error.kind == .polish
                            ? Color(red: 0.8, green: 0.6, blue: 0.2)
                            : .red)
                    Image(systemName: "arrow.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(error.correction)
                        .foregroundStyle(.green)
                        .fontWeight(.medium)
                }
                .font(.body)
                Text(error.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Fix") { onFix() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.vertical, 4)
    }
}
