import Foundation

public struct QueueItem: Sendable, Equatable, Identifiable {
    public let book: OutgoingBook
    public var state: BookState
    public var progress: Double
    public var id: UUID { book.id }
}

public struct BookQueue: Sendable, Equatable {
    public private(set) var items: [QueueItem] = []

    public init() {}

    public mutating func add(_ books: [OutgoingBook]) {
        items.append(contentsOf: books.map { QueueItem(book: $0, state: .waiting, progress: 0) })
    }

    public mutating func apply(_ id: UUID, _ state: BookState) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].state = state
        switch state {
        case .sending: items[index].progress = 0
        case .sent: items[index].progress = 1
        case .waiting, .failed: break
        }
    }

    public mutating func setProgress(_ id: UUID, _ value: Double) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].progress = value
    }

    @discardableResult
    public mutating func remove(_ id: UUID) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        if case .sending = items[index].state { return false }
        items.remove(at: index)
        return true
    }

    public mutating func clearSent() {
        items.removeAll { $0.state == .sent }
    }

    public var pendingCount: Int {
        items.count { $0.state == .waiting || $0.state == .sending }
    }

    public var hasSent: Bool {
        items.contains { $0.state == .sent }
    }
}
