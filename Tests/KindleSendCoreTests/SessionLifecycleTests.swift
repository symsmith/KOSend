import Foundation
import Testing
@testable import KindleSendCore

private let okMessage = Message(opcode: .ok, payload: [:])
private let ejectNoop = Message(opcode: .noop, payload: ["ejecting": true])

@Test func keepAliveAfterSixtySecondsIdle() {
    var machine = connectedMachine()
    #expect(machine.handle(.tick(59)).isEmpty)
    #expect(machine.handle(.tick(60)) == [.send(Message(opcode: .noop, payload: [:]))])
    #expect(machine.handle(.received(okMessage)).isEmpty)
}

@Test func missingReplyAfterFifteenSecondsCloses() {
    var machine = connectedMachine()
    _ = machine.handle(.tick(60))
    #expect(machine.handle(.tick(74)).isEmpty)
    #expect(machine.handle(.tick(75)) == [.close])
    #expect(machine.phase == .closed(.timeout))
}

@Test func keepAliveReplyReturnsToIdleAndRestartsClock() {
    var machine = connectedMachine()
    _ = machine.handle(.tick(60))
    _ = machine.handle(.received(okMessage))
    #expect(machine.handle(.tick(119)).isEmpty)
    #expect(machine.handle(.tick(120)) == [.send(Message(opcode: .noop, payload: [:]))])
}

@Test func timeoutWhileAwaitingSendBookReplyRequeuesBook() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    #expect(machine.handle(.tick(15)) == [.update(bookID: b.id, .waiting), .close])
    #expect(machine.phase == .closed(.timeout))
}

@Test func timeoutWhileAwaitingConfirmationRequeuesBook() {
    var machine = connectedMachine()
    let b = book("a.epub", length: 0)
    _ = machine.handle(.enqueue([b]))
    _ = machine.handle(.received(okMessage))
    _ = machine.handle(.tick(100))
    _ = machine.handle(.bookDataWritten(b.id))
    #expect(machine.handle(.tick(114)).isEmpty)
    #expect(machine.handle(.tick(115)) == [.update(bookID: b.id, .waiting), .close])
}

@Test func confirmationTimeoutGrowsWithBookSize() {
    var machine = connectedMachine()
    let b = book("big.pdf", length: 26_214_400)
    _ = machine.handle(.enqueue([b]))
    _ = machine.handle(.received(okMessage))
    _ = machine.handle(.tick(100))
    _ = machine.handle(.bookDataWritten(b.id))
    #expect(machine.handle(.tick(214)).isEmpty)
    #expect(machine.handle(.tick(215)) == [.update(bookID: b.id, .waiting), .close])
    #expect(machine.phase == .closed(.timeout))
}

@Test func largeBookDoesNotExtendSendBookReplyTimeout() {
    var machine = connectedMachine()
    let b = book("big.pdf", length: 26_214_400)
    _ = machine.handle(.enqueue([b]))
    #expect(machine.handle(.tick(15)) == [.update(bookID: b.id, .waiting), .close])
}

@Test func timeoutDuringHandshakeCloses() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    #expect(machine.handle(.tick(15)) == [.close])
    #expect(machine.phase == .closed(.timeout))
}

@Test func noKeepAliveWhileStreaming() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    _ = machine.handle(.received(okMessage))
    #expect(machine.handle(.tick(500)).isEmpty)
}

@Test func disconnectWhenIdleEjects() {
    var machine = connectedMachine()
    #expect(machine.handle(.disconnectRequested) == [.send(ejectNoop)])
    #expect(machine.handle(.received(okMessage)) == [.close])
    #expect(machine.phase == .closed(.ejected))
}

@Test func timeoutWhileEjectingClosesWithTimeout() {
    var machine = connectedMachine()
    _ = machine.handle(.tick(10))
    _ = machine.handle(.disconnectRequested)
    #expect(machine.handle(.tick(25)) == [.close])
    #expect(machine.phase == .closed(.timeout))
}

@Test func disconnectDuringHandshakeClosesImmediately() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    #expect(machine.handle(.disconnectRequested) == [.close])
    #expect(machine.phase == .closed(.ejected))
}

@Test func disconnectWhileAwaitingReplyEjectsAfterReply() {
    var machine = connectedMachine()
    let a = book("a.epub"), b = book("b.epub")
    _ = machine.handle(.enqueue([a, b]))
    _ = machine.handle(.received(okMessage))
    _ = machine.handle(.bookDataWritten(a.id))
    #expect(machine.handle(.disconnectRequested).isEmpty)
    #expect(machine.handle(.received(okMessage)) == [.update(bookID: a.id, .sent), .send(ejectNoop)])
    #expect(machine.handle(.received(okMessage)) == [.close])
    #expect(machine.phase == .closed(.ejected))
}

@Test func disconnectWhileAwaitingKeepAliveEjectsAfterReply() {
    var machine = connectedMachine()
    _ = machine.handle(.tick(60))
    #expect(machine.handle(.disconnectRequested).isEmpty)
    #expect(machine.handle(.received(okMessage)) == [.send(ejectNoop)])
}

@Test func disconnectWhileAwaitingReplyAppliesBookFailureThenEjects() {
    var machine = connectedMachine()
    let a = book("a.epub"), b = book("b.epub")
    _ = machine.handle(.enqueue([a, b]))
    _ = machine.handle(.disconnectRequested)
    let error = Message(opcode: .error, payload: ["message": "boom"])
    #expect(machine.handle(.received(error)) == [.update(bookID: a.id, .failed("boom")), .send(ejectNoop)])
}

@Test func disconnectWhileStreamingClosesAndRequeues() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    _ = machine.handle(.received(okMessage))
    #expect(machine.handle(.disconnectRequested) == [.update(bookID: b.id, .waiting), .close])
    #expect(machine.phase == .closed(.ejected))
}

@Test func connectionLostRequeuesInFlightBook() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    #expect(machine.handle(.connectionLost) == [.update(bookID: b.id, .waiting)])
    #expect(machine.phase == .closed(.connectionLost))
}

@Test func replacedRequeuesAndCloses() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    #expect(machine.handle(.replaced) == [.update(bookID: b.id, .waiting), .close])
    #expect(machine.phase == .closed(.replaced))
}

@Test func closedMachineIgnoresEvents() {
    var machine = connectedMachine()
    _ = machine.handle(.connectionLost)
    #expect(machine.handle(.tick(1000)).isEmpty)
    #expect(machine.handle(.enqueue([book("a.epub")])).isEmpty)
    #expect(machine.handle(.received(okMessage)).isEmpty)
    #expect(machine.handle(.disconnectRequested).isEmpty)
}

@Test func clientNoopWhileAwaitingSendBookReplyRequeuesBook() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    #expect(machine.handle(.received(Message(opcode: .noop, payload: [:]))) == [.update(bookID: b.id, .waiting), .close])
    #expect(machine.phase == .closed(.clientLeft))
}

@Test func clientNoopWhileStreamingRequeuesBook() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    _ = machine.handle(.received(okMessage))
    #expect(machine.handle(.received(Message(opcode: .noop, payload: [:]))) == [.update(bookID: b.id, .waiting), .close])
}

@Test func clientNoopWhileAwaitingConfirmationRequeuesBook() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    _ = machine.handle(.received(okMessage))
    _ = machine.handle(.bookDataWritten(b.id))
    #expect(machine.handle(.received(Message(opcode: .noop, payload: [:]))) == [.update(bookID: b.id, .waiting), .close])
}

@Test func streamChunkSizeIsAtLeastOne() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    let b = book("a.epub")
    _ = machine.handle(.connected(challenge: "C"))
    _ = machine.handle(.received(Message(opcode: .ok, payload: [
        "versionOK": true, "acceptedExtensions": ["epub"], "maxBookContentPacketLen": 0
    ])))
    _ = machine.handle(.enqueue([b]))
    _ = machine.handle(.received(okMessage))
    let commands = machine.handle(.received(okMessage))
    #expect(commands == [.stream(bookID: b.id, url: b.url, chunkSize: 1)])
}

@Test func protocolErrorWithBookInFlightRequeuesIt() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    _ = machine.handle(.received(okMessage))
    _ = machine.handle(.bookDataWritten(b.id))
    #expect(machine.handle(.received(Message(opcode: .getDeviceInformation, payload: [:]))) == [.update(bookID: b.id, .waiting), .close])
    #expect(machine.phase == .closed(.protocolError))
}

@Test func protocolErrorWhileAwaitingSendBookReplyRequeuesBook() {
    var machine = connectedMachine()
    let b = book("a.epub")
    _ = machine.handle(.enqueue([b]))
    #expect(machine.handle(.received(Message(opcode: .freeSpace, payload: [:]))) == [.update(bookID: b.id, .waiting), .close])
    #expect(machine.phase == .closed(.protocolError))
}
