import Foundation
import Testing
@testable import KindleSendCore

private func outgoing(_ name: String) -> OutgoingBook {
    OutgoingBook(id: UUID(), url: URL(fileURLWithPath: "/tmp/\(name)"), fileName: name, length: 1, lastModified: .now)
}

@Test func pendingCountsWaitingAndSending() {
    var queue = BookQueue()
    let a = outgoing("a.epub"), b = outgoing("b.epub"), c = outgoing("c.epub")
    queue.add([a, b, c])
    queue.apply(a.id, .sending)
    queue.apply(b.id, .sent)
    #expect(queue.pendingCount == 2)
}

@Test func cannotRemoveSendingBook() {
    var queue = BookQueue()
    let a = outgoing("a.epub")
    queue.add([a])
    queue.apply(a.id, .sending)
    #expect(queue.remove(a.id) == false)
    #expect(queue.items.count == 1)
}

@Test func clearSentKeepsOthers() {
    var queue = BookQueue()
    let a = outgoing("a.epub"), b = outgoing("b.epub")
    queue.add([a, b])
    queue.apply(a.id, .sent)
    queue.clearSent()
    #expect(queue.items.map(\.id) == [b.id])
}

@Test func progressResetsOnSendingAndCompletesOnSent() {
    var queue = BookQueue()
    let a = outgoing("a.epub")
    queue.add([a])
    queue.setProgress(a.id, 0.5)
    queue.apply(a.id, .sending)
    #expect(queue.items[0].progress == 0)
    queue.apply(a.id, .sent)
    #expect(queue.items[0].progress == 1)
}
