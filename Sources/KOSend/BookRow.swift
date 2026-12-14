import KOSendCore
import SwiftUI

struct BookRow: View {
    let item: QueueItem

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbolName)
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(item.book.fileName)
                .lineLimit(1)
                .truncationMode(.middle)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            Spacer(minLength: 12)
            stateView
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.book.fileName), \(stateDescription)")
    }

    @ViewBuilder
    private var stateView: some View {
        switch item.state {
        case .waiting:
            Text("Waiting")
                .foregroundStyle(.secondary)
        case .sending:
            HStack(spacing: 6) {
                ProgressView(value: item.progress)
                    .controlSize(.small)
                    .frame(width: 90)
                Text(percentText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        case .sent:
            Label {
                Text("Sent")
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        case .failed(let reason):
            Label {
                Text(reason)
                    .lineLimit(1)
            } icon: {
                Image(systemName: "xmark.octagon.fill")
                    .foregroundStyle(.red)
            }
            .help(reason)
        }
    }

    private var symbolName: String {
        switch item.book.url.pathExtension.lowercased() {
        case "pdf": "doc.richtext"
        case "cbz", "cbr": "photo.on.rectangle"
        default: "book.closed"
        }
    }

    private var percentText: String {
        item.progress.formatted(.percent.precision(.fractionLength(0)))
    }

    private var stateDescription: String {
        switch item.state {
        case .waiting: String(localized: "Waiting")
        case .sending: String(localized: "Sending, \(percentText)")
        case .sent: String(localized: "Sent")
        case .failed(let reason): String(localized: "Failed: \(reason)")
        }
    }
}
