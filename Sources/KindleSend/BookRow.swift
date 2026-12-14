import KindleSendCore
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
            Spacer(minLength: 12)
            stateView
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.book.fileName), \(stateDescription)")
    }

    @ViewBuilder
    private var stateView: some View {
        switch item.state {
        case .waiting:
            Text("En attente")
                .foregroundStyle(.secondary)
        case .sending:
            HStack(spacing: 6) {
                ProgressView(value: item.progress)
                    .frame(width: 90)
                Text(percentText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        case .sent:
            Label {
                Text("Envoyé")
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
        case .waiting: "En attente"
        case .sending: "Envoi en cours, \(percentText)"
        case .sent: "Envoyé"
        case .failed(let reason): "Échec : \(reason)"
        }
    }
}
