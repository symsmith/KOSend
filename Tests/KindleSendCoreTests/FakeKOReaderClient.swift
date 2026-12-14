import Foundation
import Network
@testable import KindleSendCore

enum FakeClientError: Error {
    case socket(Int32)
    case noDiscoveryReply
    case badDiscoveryReply(String)
    case connectionFailed(String)
    case closed
    case badFrame
}

@MainActor
final class FakeKOReaderClient {
    private(set) var receivedFiles: [String: Data] = [:]
    private(set) var displayedMessages: [String] = []
    var password: String?
    private var connection: NWConnection?
    private var runTask: Task<Void, Never>?
    private var buffer = Data()
    private var dropped = false

    func discover(port: UInt16) async throws -> UInt16 {
        let reply = try await Task.detached { try exchangeHello(port: port) }.value
        guard let last = reply.split(whereSeparator: { !$0.isNumber }).last, let tcpPort = UInt16(last) else {
            throw FakeClientError.badDiscoveryReply(reply)
        }
        return tcpPort
    }

    func connect(port: UInt16) async throws {
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else { throw FakeClientError.connectionFailed("port \(port)") }
        let connection = NWConnection(host: "127.0.0.1", port: endpointPort, using: .tcp)
        self.connection = connection
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.stateUpdateHandler = { [weak connection] state in
                switch state {
                case .ready:
                    connection?.stateUpdateHandler = nil
                    continuation.resume()
                case .failed(let error), .waiting(let error):
                    connection?.stateUpdateHandler = nil
                    continuation.resume(throwing: FakeClientError.connectionFailed("\(error)"))
                default:
                    break
                }
            }
            connection.start(queue: .main)
        }
        runTask = Task { try? await self.run() }
    }

    func finished() async {
        await runTask?.value
    }

    func run() async throws {
        while !dropped {
            let message = try await readMessage()
            guard !dropped else { return }
            switch message.opcode {
            case .getInitializationInfo:
                send(.ok, [
                    "acceptedExtensions": ["epub"],
                    "maxBookContentPacketLen": 4096,
                    "versionOK": true,
                    "canSendOkToSendbook": true,
                    "deviceName": "KOReader (Fake)",
                    "passwordHash": .string(passwordHash(challenge: message.payload["passwordChallenge"]?.stringValue))
                ])
            case .getDeviceInformation:
                send(.ok, ["device_info": ["device_name": "KOReader (Fake)"], "version": "1", "device_version": "1"])
            case .noop:
                send(.ok, [:])
                if message.payload["ejecting"]?.boolValue == true {
                    let connection = connection
                    connection?.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                        connection?.cancel()
                    })
                    return
                }
            case .displayMessage:
                displayedMessages.append(message.payload["message"]?.stringValue ?? "")
            case .sendBook:
                let lpath = message.payload["lpath"]?.stringValue ?? ""
                if lpath.hasPrefix("bad") {
                    send(.error, ["message": "Invalid file name"])
                    continue
                }
                send(.ok, [:])
                let bytes = try await readBytes(message.payload["length"]?.intValue ?? 0)
                guard !dropped else { return }
                receivedFiles[lpath] = bytes
            default:
                break
            }
        }
    }

    private func passwordHash(challenge: String?) -> String {
        guard let password, let challenge else { return "" }
        return PasswordHash.compute(password: password, challenge: challenge)
    }

    func dropWithoutClosing() {
        dropped = true
    }

    private func send(_ opcode: Opcode, _ payload: JSONObject) {
        connection?.send(content: MessageCodec.encode(Message(opcode: opcode, payload: payload)), completion: .contentProcessed { _ in })
    }

    private func readMessage() async throws -> Message {
        while true {
            if let message = try takeFrame() { return message }
            try await receiveMore()
        }
    }

    private func readBytes(_ count: Int) async throws -> Data {
        while buffer.count < count {
            try await receiveMore()
        }
        let bytes = buffer.prefix(count)
        buffer = Data(buffer.dropFirst(count))
        return Data(bytes)
    }

    private func takeFrame() throws -> Message? {
        guard let bracket = buffer.firstIndex(of: UInt8(ascii: "[")) else { return nil }
        guard let length = Int(String(decoding: buffer[buffer.startIndex..<bracket], as: UTF8.self)) else {
            throw FakeClientError.badFrame
        }
        guard buffer.endIndex - bracket >= length else { return nil }
        let body = buffer[bracket..<(bracket + length)]
        buffer = Data(buffer[(bracket + length)...])
        let values = try JSONDecoder().decode([JSONValue].self, from: body)
        guard values.count == 2, let raw = values[0].intValue, let opcode = Opcode(rawValue: raw),
              case .object(let payload) = values[1]
        else {
            throw FakeClientError.badFrame
        }
        return Message(opcode: opcode, payload: payload)
    }

    private func receiveMore() async throws {
        guard let connection else { throw FakeClientError.closed }
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(throwing: isComplete ? FakeClientError.closed : FakeClientError.badFrame)
                }
            }
        }
        buffer.append(data)
    }
}

func makeIPv4Address(port: UInt16, loopback: Bool) -> sockaddr_in {
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = port.bigEndian
    address.sin_addr.s_addr = loopback ? inet_addr("127.0.0.1") : INADDR_ANY
    return address
}

func bindSocket(_ fd: Int32, port: UInt16) -> Bool {
    var address = makeIPv4Address(port: port, loopback: false)
    return withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
        }
    }
}

func localPort(of fd: Int32) -> UInt16 {
    var address = sockaddr_in()
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    _ = withUnsafeMutablePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
    }
    return UInt16(bigEndian: address.sin_port)
}

private func exchangeHello(port: UInt16) throws -> String {
    let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
    guard fd >= 0 else { throw FakeClientError.socket(errno) }
    defer { close(fd) }
    var timeout = timeval(tv_sec: 3, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    guard bindSocket(fd, port: 0) else { throw FakeClientError.socket(errno) }
    var destination = makeIPv4Address(port: port, loopback: true)
    let hello = Array("hello".utf8)
    let sent = withUnsafePointer(to: &destination) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            sendto(fd, hello, hello.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    guard sent == hello.count else { throw FakeClientError.socket(errno) }
    var reply = [UInt8](repeating: 0, count: 1024)
    let received = recv(fd, &reply, reply.count, 0)
    guard received > 0 else { throw FakeClientError.noDiscoveryReply }
    return String(decoding: reply.prefix(received), as: UTF8.self)
}
