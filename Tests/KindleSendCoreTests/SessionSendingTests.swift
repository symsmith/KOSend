import Foundation
import Testing
@testable import KindleSendCore

func book(_ name: String, length: Int = 10) -> OutgoingBook {
    OutgoingBook(id: UUID(), url: URL(fileURLWithPath: "/tmp/\(name)"), fileName: name, length: length, lastModified: Date(timeIntervalSince1970: 0))
}

private let okMessage = Message(opcode: .ok, payload: [:])

@Test func sendBookPayloadMatchesSpec() {
    var machine = connectedMachine()
    let b = book("Dune: tome 1.epub", length: 123)
    let commands = machine.handle(.enqueue([b]))
    #expect(commands.first == .update(bookID: b.id, .sending))
    guard case .send(let m) = commands.last else { Issue.record(); return }
    #expect(m.opcode == .sendBook)
    #expect(m.payload["lpath"] == "Dune_ tome 1.epub")
    #expect(m.payload["length"] == 123)
    #expect(m.payload["thisBook"] == 0)
    #expect(m.payload["totalBooks"] == 1)
    #expect(m.payload["willStreamBooks"] == true)
    #expect(m.payload["willStreamBinary"] == true)
    #expect(m.payload["wantsSendOkToSendbook"] == true)
    #expect(m.payload["canSupportLpathChanges"] == true)
    #expect(m.payload["metadata"]?["title"] == "Dune: tome 1")
    #expect(m.payload["metadata"]?["authors"] == [])
    #expect(m.payload["metadata"]?["lpath"] == "Dune_ tome 1.epub")
    #expect(m.payload["metadata"]?["size"] == 123)
    #expect(m.payload["metadata"]?["uuid"] == .string(b.id.uuidString.lowercased()))
    #expect(m.payload["metadata"]?["last_modified"] == "1970-01-01T00:00:00Z")
}

@Test func okStreamsThenConfirmsWithNoop() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    #expect(machine.handle(.received(okMessage)) == [.stream(bookID: b.id, url: b.url, chunkSize: 4096)])
    #expect(machine.handle(.bookDataWritten(b.id)) == [.send(Message(opcode: .noop, payload: [:]))])
    #expect(machine.handle(.received(okMessage)) == [.update(bookID: b.id, .sent)])
}

@Test func clientErrorFailsBookAndMovesOn() {
    var machine = connectedMachine()
    let a = book("a.epub"), b = book("b.epub")
    _ = machine.handle(.enqueue([a, b]))
    let commands = machine.handle(.received(Message(opcode: .error, payload: ["message": "No space left on device"])))
    #expect(commands.first == .update(bookID: a.id, .failed("No space left on device")))
    #expect(commands.contains(.update(bookID: b.id, .sending)))
}

@Test func clientErrorWithoutMessageUsesDefault() {
    var machine = connectedMachine()
    let a = book("a.epub")
    _ = machine.handle(.enqueue([a]))
    #expect(machine.handle(.received(Message(opcode: .error, payload: [:]))) == [.update(bookID: a.id, .failed("Erreur inconnue"))])
}

@Test func refusedExtensionFailsWithoutSending() {
    var machine = connectedMachine()
    let notes = book("Notes.pages"), dune = book("Dune.epub")
    let commands = machine.handle(.enqueue([notes, dune]))
    #expect(commands.first == .update(bookID: notes.id, .failed("Format refusé par KOReader")))
    #expect(commands.contains(.update(bookID: dune.id, .sending)))
}

@Test func batchNumbersBooks() {
    var machine = connectedMachine()
    let books = [book("a.epub"), book("b.epub"), book("c.epub")]
    var commands = machine.handle(.enqueue(books))
    var seen: [JSONValue?] = []
    for b in books {
        if case .send(let m) = commands.last { seen.append(m.payload["thisBook"]); #expect(m.payload["totalBooks"] == 3) }
        _ = machine.handle(.received(okMessage))
        _ = machine.handle(.bookDataWritten(b.id))
        commands = machine.handle(.received(okMessage))
    }
    #expect(seen == [0, 1, 2])
}

@Test func totalBooksExcludesRefusedAndGrowsWithLateArrivals() {
    var machine = connectedMachine()
    let a = book("a.epub"), refused = book("x.pages"), b = book("b.epub"), late = book("c.epub")
    _ = machine.handle(.enqueue([a, refused, b]))
    _ = machine.handle(.enqueue([late]))
    _ = machine.handle(.received(okMessage))
    _ = machine.handle(.bookDataWritten(a.id))
    var commands = machine.handle(.received(okMessage))
    guard case .send(let second) = commands.last else { Issue.record(); return }
    #expect(second.payload["thisBook"] == 1)
    #expect(second.payload["totalBooks"] == 3)
    _ = machine.handle(.received(okMessage))
    _ = machine.handle(.bookDataWritten(b.id))
    commands = machine.handle(.received(okMessage))
    guard case .send(let third) = commands.last else { Issue.record(); return }
    #expect(third.payload["thisBook"] == 2)
    #expect(third.payload["totalBooks"] == 3)
}

@Test func newBatchRestartsNumbering() {
    var machine = connectedMachine()
    let a = book("a.epub"), b = book("b.epub")
    _ = machine.handle(.enqueue([a]))
    _ = machine.handle(.received(okMessage))
    _ = machine.handle(.bookDataWritten(a.id))
    _ = machine.handle(.received(okMessage))
    guard case .send(let m) = machine.handle(.enqueue([b])).last else { Issue.record(); return }
    #expect(m.payload["thisBook"] == 0)
    #expect(m.payload["totalBooks"] == 1)
}

@Test func booksQueuedDuringHandshakeWaitUntilConnected() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    #expect(machine.handle(.enqueue([book("a.epub")])).isEmpty)
}

@Test func booksQueuedDuringHandshakeStartAfterDeviceInfo() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    let a = book("a.epub")
    _ = machine.handle(.connected(challenge: "C"))
    _ = machine.handle(.enqueue([a]))
    _ = machine.handle(.received(Message(opcode: .ok, payload: [
        "versionOK": true, "acceptedExtensions": ["epub"], "maxBookContentPacketLen": 4096
    ])))
    let commands = machine.handle(.received(okMessage))
    #expect(commands.first == .update(bookID: a.id, .sending))
}

@Test func removedWaitingBookIsNotSent() {
    var machine = connectedMachine()
    let a = book("a.epub"), b = book("b.epub")
    _ = machine.handle(.enqueue([a, b]))
    _ = machine.handle(.remove(b.id))
    _ = machine.handle(.received(okMessage))
    _ = machine.handle(.bookDataWritten(a.id))
    #expect(machine.handle(.received(okMessage)) == [.update(bookID: a.id, .sent)])
}

@Test func removeNeverAffectsInFlightBook() {
    var machine = connectedMachine()
    let a = book("a.epub")
    _ = machine.handle(.enqueue([a]))
    #expect(machine.handle(.remove(a.id)).isEmpty)
    #expect(machine.handle(.received(okMessage)) == [.stream(bookID: a.id, url: a.url, chunkSize: 4096)])
}

@Test func unreadableFileFailsAndClosesSession() {
    var machine = connectedMachine()
    let a = book("a.epub"), b = book("b.epub")
    _ = machine.handle(.enqueue([a, b]))
    _ = machine.handle(.received(okMessage))
    #expect(machine.handle(.bookUnreadable(a.id, "Fichier introuvable")) == [.update(bookID: a.id, .failed("Fichier introuvable")), .close])
    #expect(machine.phase == .closed(.protocolError))
}

@Test func unreadableForAnotherBookIsIgnored() {
    var machine = connectedMachine()
    let a = book("a.epub")
    _ = machine.handle(.enqueue([a]))
    _ = machine.handle(.received(okMessage))
    #expect(machine.handle(.bookUnreadable(UUID(), "x")).isEmpty)
    #expect(machine.phase == .connected(deviceName: "KOReader (Kindle)"))
}

@Test func okWhileIdleIsProtocolError() {
    var machine = connectedMachine()
    #expect(machine.handle(.received(okMessage)) == [.close])
    #expect(machine.phase == .closed(.protocolError))
}
