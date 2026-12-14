import Foundation

public struct SessionConfig: Sendable {
    public var password: String?
    public var libraryUUID: String

    public init(password: String?, libraryUUID: String) {
        self.password = password
        self.libraryUUID = libraryUUID
    }
}

public enum CloseReason: Sendable, Equatable {
    case invalidPassword, versionMismatch, clientLeft, ejected, timeout, protocolError, connectionLost, replaced
}

public enum SessionPhase: Sendable, Equatable {
    case handshaking
    case connected(deviceName: String)
    case closed(CloseReason)
}

public enum BookState: Sendable, Equatable { case waiting, sending, sent, failed(String) }

public enum SessionEvent: Sendable {
    case connected(challenge: String)
    case received(Message)
    case enqueue([OutgoingBook])
    case remove(UUID)
    case bookDataWritten(UUID)
    case bookUnreadable(UUID, String)
    case tick(TimeInterval)
    case disconnectRequested
    case connectionLost
    case replaced
}

public enum SessionCommand: Sendable, Equatable {
    case send(Message)
    case stream(bookID: UUID, url: URL, chunkSize: Int)
    case close
    case update(bookID: UUID, BookState)
}

public struct SessionMachine: Sendable {
    private enum State: Sendable {
        case awaitingInitInfo
        case awaitingDeviceInfo
        case idle
        case awaitingSendBookReply(OutgoingBook)
        case streaming(OutgoingBook)
        case awaitingConfirmation(OutgoingBook)
        case awaitingKeepAlive
        case ejecting
        case closed(CloseReason)
    }

    private static let validExtensions: [JSONValue] = [
        "epub", "pdf", "mobi", "azw", "azw3", "cbz", "cbr", "djvu", "fb2", "txt",
        "html", "htm", "rtf", "docx", "chm", "pdb", "md", "xps"
    ]

    private let config: SessionConfig
    private var state: State = .awaitingInitInfo
    private var challenge = ""
    private var deviceName = "KOReader"
    private var acceptedExtensions: [String] = []
    private var maxPacketLength = 4096
    private var pending: [OutgoingBook] = []

    public init(config: SessionConfig) {
        self.config = config
    }

    public var phase: SessionPhase {
        switch state {
        case .awaitingInitInfo, .awaitingDeviceInfo: .handshaking
        case .closed(let reason): .closed(reason)
        default: .connected(deviceName: deviceName)
        }
    }

    public mutating func handle(_ event: SessionEvent) -> [SessionCommand] {
        switch event {
        case .connected(let challenge):
            self.challenge = challenge
            return [.send(initializationInfo())]
        case .received(let message):
            return receive(message)
        case .enqueue(let books):
            pending.append(contentsOf: books)
            return []
        case .remove, .bookDataWritten, .bookUnreadable, .tick,
             .disconnectRequested, .connectionLost, .replaced:
            return []
        }
    }

    private func initializationInfo() -> Message {
        Message(opcode: .getInitializationInfo, payload: [
            "serverProtocolVersion": 1,
            "validExtensions": .array(Self.validExtensions),
            "passwordChallenge": .string(requiresPassword ? challenge : ""),
            "currentLibraryName": "KindleSend",
            "currentLibraryUUID": .string(config.libraryUUID),
            "calibre_version": [8, 0, 0],
            "canSupportLpathChanges": true
        ])
    }

    private var requiresPassword: Bool {
        !(config.password ?? "").isEmpty
    }

    private mutating func close(_ reason: CloseReason, _ commands: [SessionCommand] = []) -> [SessionCommand] {
        state = .closed(reason)
        return commands + [.close]
    }

    private mutating func receive(_ message: Message) -> [SessionCommand] {
        if case .closed = state { return [] }
        if message.opcode == .noop { return close(.clientLeft) }
        switch state {
        case .awaitingInitInfo:
            return receiveInitInfo(message)
        case .awaitingDeviceInfo:
            guard message.opcode == .ok else { return close(.protocolError) }
            state = .idle
            return []
        default:
            return close(.protocolError)
        }
    }

    private mutating func receiveInitInfo(_ message: Message) -> [SessionCommand] {
        guard message.opcode == .ok else { return close(.protocolError) }
        let payload = message.payload
        guard payload["versionOK"]?.boolValue != false else { return close(.versionMismatch) }
        if let password = config.password, requiresPassword,
           payload["passwordHash"]?.stringValue != PasswordHash.compute(password: password, challenge: challenge) {
            return close(.invalidPassword, [.send(Message(opcode: .displayMessage, payload: [
                "messageKind": 1, "message": "Mot de passe invalide"
            ]))])
        }
        acceptedExtensions = payload["acceptedExtensions"]?.arrayValue?.compactMap(\.stringValue) ?? []
        maxPacketLength = payload["maxBookContentPacketLen"]?.intValue ?? 4096
        deviceName = payload["deviceName"]?.stringValue ?? "KOReader"
        state = .awaitingDeviceInfo
        return [.send(Message(opcode: .getDeviceInformation, payload: [:]))]
    }
}
