import AppKit
import KOSendCore
import SwiftUI

struct ContentView: View {
    let model: AppModel
    @Binding var isImporting: Bool
    @State private var selection = Set<UUID>()
    @State private var isDropTargeted = false

    var body: some View {
        let status = ConnectionStatus(
            phase: model.phase,
            listenError: model.listenError,
            listening: model.listening,
            address: model.addressText
        )
        VStack(spacing: 0) {
            StatusHeader(status: status)
            Divider()
            if model.queue.items.isEmpty {
                ContentUnavailableView(
                    "No Books",
                    systemImage: "books.vertical",
                    description: Text("Drop books here, or press ⌘O.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                bookList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls: urls)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(3)
                    .allowsHitTesting(false)
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                model.add(urls: urls)
            }
        }
        .navigationSubtitle(status.state.shortText)
        .toolbar {
            ToolbarItemGroup {
                Button("Add Books…", systemImage: "plus") { isImporting = true }
                    .help("Add Books…")
                Button("Clear Sent", systemImage: "checkmark.circle") { model.clearSent() }
                    .help("Clear Sent")
                    .disabled(!model.queue.hasSent)
                if case .connected = model.phase {
                    Button("Disconnect", systemImage: "eject") { model.disconnect() }
                        .help("Disconnect")
                }
            }
        }
    }

    private var bookList: some View {
        List(model.queue.items, selection: $selection) { item in
            BookRow(item: item)
        }
        .onDeleteCommand { remove(selection) }
        .contextMenu(forSelectionType: UUID.self) { ids in
            if !ids.isEmpty {
                Button("Remove from Queue") { remove(ids) }
                    .disabled(!ids.contains(where: isRemovable))
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(urls(for: ids))
                }
            }
        }
    }

    private func remove(_ ids: Set<UUID>) {
        for id in ids {
            model.remove(id)
        }
        selection.formIntersection(model.queue.items.map(\.id))
    }

    private func isRemovable(_ id: UUID) -> Bool {
        guard let item = model.queue.items.first(where: { $0.id == id }) else { return false }
        return item.state != .sending
    }

    private func urls(for ids: Set<UUID>) -> [URL] {
        model.queue.items.filter { ids.contains($0.id) }.map(\.book.url)
    }
}
