import Foundation

public struct Message: Sendable, Equatable {
    public let opcode: Opcode
    public let payload: JSONObject

    public init(opcode: Opcode, payload: JSONObject) {
        self.opcode = opcode
        self.payload = payload
    }
}

public enum CodecError: Error, Equatable {
    case invalidLength
    case invalidJSON
    case unknownOpcode(Int)
}

public enum MessageCodec {
    public static func encode(_ message: Message) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let body = (try? encoder.encode([JSONValue.int(message.opcode.rawValue), .object(message.payload)])) ?? Data("[]".utf8)
        return Data("\(body.count)".utf8) + body
    }
}

public struct FrameDecoder: Sendable {
    static let maxFrameLength = 16_777_216

    private var buffer = Data()

    public init() {}

    public mutating func append(_ data: Data) throws -> [Message] {
        buffer.append(data)
        var messages: [Message] = []
        while let message = try nextMessage() {
            messages.append(message)
        }
        return messages
    }

    private mutating func nextMessage() throws -> Message? {
        let bracket = buffer.firstIndex(of: UInt8(ascii: "["))
        let prefix = bracket.map { buffer[buffer.startIndex..<$0] } ?? buffer
        guard prefix.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) else {
            throw CodecError.invalidLength
        }
        guard prefix.count <= String(Self.maxFrameLength).utf8.count else {
            throw CodecError.invalidLength
        }
        guard let bracket else { return nil }
        guard !prefix.isEmpty,
              let length = Int(String(decoding: prefix, as: UTF8.self)),
              length <= Self.maxFrameLength
        else {
            throw CodecError.invalidLength
        }
        guard length <= buffer.endIndex - bracket else { return nil }
        let end = bracket + length
        let body = buffer[bracket..<end]
        buffer = Data(buffer[end...])
        return try Self.decode(body)
    }

    private static func decode(_ body: Data) throws -> Message {
        guard let values = try? JSONDecoder().decode([JSONValue].self, from: body),
              values.count == 2,
              let rawOpcode = values[0].intValue,
              case .object(let payload) = values[1]
        else {
            throw CodecError.invalidJSON
        }
        guard let opcode = Opcode(rawValue: rawOpcode) else {
            throw CodecError.unknownOpcode(rawOpcode)
        }
        return Message(opcode: opcode, payload: payload)
    }
}
