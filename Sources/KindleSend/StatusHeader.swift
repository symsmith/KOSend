import KindleSendCore
import SwiftUI

extension ConnectionStatus.State {
    var tint: Color {
        switch self {
        case .connected: .green
        case .handshaking, .waiting: .orange
        case .listenFailed, .passwordRefused: .red
        }
    }

    var isPending: Bool {
        switch self {
        case .handshaking, .waiting: true
        case .listenFailed, .connected, .passwordRefused: false
        }
    }
}

struct StatusHeader: View {
    let status: ConnectionStatus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "circle.fill")
                .font(.caption2)
                .foregroundStyle(status.state.tint)
                .symbolEffect(.pulse, options: .repeating, isActive: status.state.isPending && !reduceMotion)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.state.title)
                    .font(.headline)
                if let detail = status.state.detail {
                    secondary(detail)
                }
                if let address = status.manualAddressText {
                    secondary(address)
                }
                ForEach(status.warnings, id: \.text) { warning in
                    Label {
                        secondary(warning.text)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .font(.subheadline)
                    .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private func secondary(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}
