import Testing
import Foundation
@testable import KindleSendCore

@Test func encodePrefixesByteLength() throws {
    let data = MessageCodec.encode(Message(opcode: .ok, payload: [:]))
    #expect(String(decoding: data, as: UTF8.self) == "6[0,{}]")
}

@Test func encodeCountsUTF8Bytes() throws {
    let data = MessageCodec.encode(Message(opcode: .ok, payload: ["t": "é"]))
    let text = String(decoding: data, as: UTF8.self)
    let bracket = text.firstIndex(of: "[")!
    #expect(Int(text[..<bracket])! == data.count - text.utf8.distance(from: text.startIndex, to: bracket))
}

@Test func decodesMessageSplitAcrossReads() throws {
    var decoder = FrameDecoder()
    let full = Data("16[0, {\"a\": true}]".utf8)
    #expect(try decoder.append(full.prefix(5)).isEmpty)
    #expect(try decoder.append(full.dropFirst(5)) == [Message(opcode: .ok, payload: ["a": true])])
}

@Test func decodesTwoMessagesInOneRead() throws {
    var decoder = FrameDecoder()
    let messages = try decoder.append(Data("8[12, {}]12[0, {\"x\":1}]".utf8))
    #expect(messages.map(\.opcode) == [.noop, .ok])
}

@Test func roundTripsNestedPayload() throws {
    let message = Message(opcode: .sendBook, payload: ["metadata": ["authors": [], "title": "Dune"], "length": 42])
    var decoder = FrameDecoder()
    #expect(try decoder.append(MessageCodec.encode(message)) == [message])
}

@Test func rejectsUnknownOpcode() throws {
    var decoder = FrameDecoder()
    #expect(throws: CodecError.unknownOpcode(99)) { try decoder.append(Data("7[99,{}]".utf8)) }
}

@Test func rejectsHugeLengthWithoutCrashing() throws {
    var decoder = FrameDecoder()
    #expect(throws: CodecError.invalidLength) { try decoder.append(Data("9223372036854775807[".utf8)) }
}

@Test func rejectsLengthAboveCap() throws {
    var decoder = FrameDecoder()
    #expect(throws: CodecError.invalidLength) { try decoder.append(Data("16777217[0,{}]".utf8)) }
}

@Test func rejectsLongDigitRunWithoutBracket() throws {
    var decoder = FrameDecoder()
    #expect(throws: CodecError.invalidLength) { try decoder.append(Data("123456789".utf8)) }
}

@Test func rejectsLeadingGarbage() throws {
    var decoder = FrameDecoder()
    #expect(throws: CodecError.invalidLength) { try decoder.append(Data("x6[0,{}]".utf8)) }
}

@Test func rejectsEmptyLength() throws {
    var decoder = FrameDecoder()
    #expect(throws: CodecError.invalidLength) { try decoder.append(Data("[0,{}]".utf8)) }
}

@Test func rejectsInvalidJSONWithCorrectLength() throws {
    var decoder = FrameDecoder()
    #expect(throws: CodecError.invalidJSON) { try decoder.append(Data("6[0,{x}".utf8)) }
}

@Test func decodesFrameSplitInsideLengthDigits() throws {
    var decoder = FrameDecoder()
    #expect(try decoder.append(Data("1".utf8)).isEmpty)
    #expect(try decoder.append(Data("6[0, {\"a\": true}]".utf8)) == [Message(opcode: .ok, payload: ["a": true])])
}
