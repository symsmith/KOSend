import Foundation
import Testing
@testable import KindleSendCore

private func initInfoReply(versionOK: Bool = true, passwordHash: String = "") -> Message {
    Message(opcode: .ok, payload: [
        "versionOK": .bool(versionOK), "passwordHash": .string(passwordHash),
        "acceptedExtensions": ["epub", "pdf"], "maxBookContentPacketLen": 4096,
        "canSendOkToSendbook": true, "deviceName": "KOReader (Kindle)"
    ])
}

func connectedMachine(password: String? = nil, extensions: [JSONValue] = ["epub", "pdf"]) -> SessionMachine {
    var machine = SessionMachine(config: SessionConfig(password: password, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    let hash = password.map { PasswordHash.compute(password: $0, challenge: "C") } ?? ""
    _ = machine.handle(.received(Message(opcode: .ok, payload: [
        "versionOK": true, "passwordHash": .string(hash),
        "acceptedExtensions": .array(extensions), "maxBookContentPacketLen": 4096,
        "canSendOkToSendbook": true, "deviceName": "KOReader (Kindle)"
    ])))
    _ = machine.handle(.received(Message(opcode: .ok, payload: [:])))
    return machine
}

@Test func connectSendsInitializationInfo() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    let commands = machine.handle(.connected(challenge: "C"))
    guard case .send(let m) = commands.first else { Issue.record(); return }
    #expect(m.opcode == .getInitializationInfo)
    #expect(m.payload["serverProtocolVersion"] == 1)
    #expect(m.payload["passwordChallenge"] == "")
    #expect(m.payload["currentLibraryName"] == "KindleSend")
    #expect(m.payload["currentLibraryUUID"] == "LIB")
    #expect(m.payload["calibre_version"] == [8, 0, 0])
    #expect(m.payload["canSupportLpathChanges"] == true)
    #expect(machine.phase == .handshaking)
}

@Test func challengeIsSentOnlyWithPassword() {
    var machine = SessionMachine(config: SessionConfig(password: "pw", libraryUUID: "LIB"))
    guard case .send(let m) = machine.handle(.connected(challenge: "C")).first else { Issue.record(); return }
    #expect(m.payload["passwordChallenge"] == "C")
}

@Test func initReplyLeadsToDeviceInformationThenConnected() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    #expect(machine.handle(.received(initInfoReply())) == [.send(Message(opcode: .getDeviceInformation, payload: [:]))])
    #expect(machine.handle(.received(Message(opcode: .ok, payload: [:]))).isEmpty)
    #expect(machine.phase == .connected(deviceName: "KOReader (Kindle)"))
}

@Test func wrongPasswordDisplaysMessageAndCloses() {
    var machine = SessionMachine(config: SessionConfig(password: "pw", libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    let commands = machine.handle(.received(initInfoReply(passwordHash: "bad")))
    #expect(commands == [.send(Message(opcode: .displayMessage, payload: ["messageKind": 1, "message": "Mot de passe invalide"])), .close])
    #expect(machine.phase == .closed(.invalidPassword))
}

@Test func rightPasswordIsAccepted() {
    var machine = SessionMachine(config: SessionConfig(password: "pw", libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    let hash = PasswordHash.compute(password: "pw", challenge: "C")
    #expect(machine.handle(.received(initInfoReply(passwordHash: hash))) == [.send(Message(opcode: .getDeviceInformation, payload: [:]))])
}

@Test func versionMismatchCloses() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    #expect(machine.handle(.received(initInfoReply(versionOK: false))) == [.close])
    #expect(machine.phase == .closed(.versionMismatch))
}

@Test func clientNoopEndsSessionWithoutReply() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    #expect(machine.handle(.received(Message(opcode: .noop, payload: [:]))) == [.close])
    #expect(machine.phase == .closed(.clientLeft))
}

@Test func unexpectedOpcodeIsProtocolError() {
    var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
    _ = machine.handle(.connected(challenge: "C"))
    #expect(machine.handle(.received(Message(opcode: .sendBook, payload: [:]))) == [.close])
    #expect(machine.phase == .closed(.protocolError))
}

@Test func missingOrNonBoolVersionOKCloses() {
    for value in [nil, JSONValue.string("true")] {
        var machine = SessionMachine(config: SessionConfig(password: nil, libraryUUID: "LIB"))
        _ = machine.handle(.connected(challenge: "C"))
        var payload = initInfoReply().payload
        payload["versionOK"] = value
        #expect(machine.handle(.received(Message(opcode: .ok, payload: payload))) == [.close])
        #expect(machine.phase == .closed(.versionMismatch))
    }
}

@Test func connectedEventOutsideInitialStateIsIgnored() {
    var machine = connectedMachine()
    #expect(machine.handle(.connected(challenge: "X")).isEmpty)
    #expect(machine.phase == .connected(deviceName: "KOReader (Kindle)"))
}
