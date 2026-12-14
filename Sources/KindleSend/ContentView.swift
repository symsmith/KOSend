import AppKit
import KindleSendCore
import SwiftUI

struct ContentView: View {
    let model: AppModel
    @Binding var isImporting: Bool
    @State private var selection = Set<UUID>()
    @State private var isDropTargeted = false

    var body: some View {
        let status = ConnectionStatus(
            phase: model.phase,
            portConflict: model.listening?.conflict ?? false,
            listenError: model.listenError,
            address: model.addressText
        )
        VStack(spacing: 0) {
            StatusHeader(status: status)
            Divider()
            if model.queue.items.isEmpty {
                ContentUnavailableView(
                    "Aucun livre",
                    systemImage: "books.vertical",
                    description: Text("Glisse des livres ici, ou utilise ⌘O.")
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
        .navigationSubtitle(status.shortText)
        .toolbar {
            ToolbarItemGroup {
                Button("Ajouter des livres…", systemImage: "plus") { isImporting = true }
                    .help("Ajouter des livres…")
                Button("Vider les envoyés", systemImage: "checkmark.circle") { model.clearSent() }
                    .help("Vider les envoyés")
                    .disabled(!model.queue.hasSent)
                if case .connected = model.phase {
                    Button("Déconnecter", systemImage: "eject") { model.disconnect() }
                        .help("Déconnecter")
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
                Button("Retirer de la file") { remove(ids) }
                    .disabled(!ids.contains(where: isRemovable))
                Button("Afficher dans le Finder") {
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
