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
    private var batchIndex = 0
    private var batchTotal = 0
    private var now: TimeInterval = 0
    private var lastSent: TimeInterval = 0
    private var ejectPending = false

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
        if case .closed = state { return [] }
        if case .tick(let time) = event { now = time }
        let commands = dispatch(event)
        if commands.contains(where: { if case .send = $0 { true } else { false } }) { lastSent = now }
        return commands
    }

    private mutating func dispatch(_ event: SessionEvent) -> [SessionCommand] {
        switch event {
        case .connected(let challenge):
            guard case .awaitingInitInfo = state else { return [] }
            self.challenge = challenge
            return [.send(initializationInfo())]
        case .received(let message):
            return receive(message)
        case .enqueue(let books):
            pending.append(contentsOf: books)
            if batchTotal > 0 { batchTotal += books.filter(isSendable).count }
            if case .idle = state { return startNext() }
            return []
        case .remove(let id):
            if let index = pending.firstIndex(where: { $0.id == id }) {
                let removed = pending.remove(at: index)
                if batchTotal > 0, isSendable(removed) { batchTotal -= 1 }
            }
            return []
        case .bookDataWritten(let id):
            guard case .streaming(let book) = state, book.id == id else { return [] }
            state = .awaitingConfirmation(book)
            return [.send(Message(opcode: .noop, payload: [:]))]
        case .bookUnreadable(let id, let reason):
            guard case .streaming(let book) = state, book.id == id else { return [] }
            state = .closed(.protocolError)
            return [.update(bookID: book.id, .failed(reason)), .close]
        case .tick:
            return checkTimers()
        case .disconnectRequested:
            return requestDisconnect()
        case .connectionLost:
            let commands = requeueInFlight()
            state = .closed(.connectionLost)
            return commands
        case .replaced:
            return close(.replaced)
        }
    }

    private var inFlightBook: OutgoingBook? {
        switch state {
        case .awaitingSendBookReply(let book), .streaming(let book), .awaitingConfirmation(let book): book
        default: nil
        }
    }

    private func requeueInFlight() -> [SessionCommand] {
        inFlightBook.map { [.update(bookID: $0.id, .waiting)] } ?? []
    }

    private mutating func checkTimers() -> [SessionCommand] {
        switch state {
        case .idle:
            guard now - lastSent >= 60 else { return [] }
            state = .awaitingKeepAlive
            return [.send(Message(opcode: .noop, payload: [:]))]
        case .awaitingConfirmation(let book):
            guard now - lastSent >= Self.confirmationTimeout(for: book) else { return [] }
            return close(.timeout)
        case .awaitingInitInfo, .awaitingDeviceInfo, .awaitingSendBookReply, .awaitingKeepAlive, .ejecting:
            guard now - lastSent >= 15 else { return [] }
            return close(.timeout)
        case .streaming, .closed:
            return []
        }
    }

    private static func confirmationTimeout(for book: OutgoingBook) -> TimeInterval {
        max(15, 15 + Double(book.length) / 262_144)
    }

    private mutating func requestDisconnect() -> [SessionCommand] {
        switch state {
        case .awaitingInitInfo, .awaitingDeviceInfo:
            return close(.ejected)
        case .idle:
            return eject()
        case .awaitingSendBookReply, .awaitingConfirmation, .awaitingKeepAlive:
            ejectPending = true
            return []
        case .streaming:
            return close(.ejected)
        case .ejecting, .closed:
            return []
        }
    }

    private mutating func eject() -> [SessionCommand] {
        state = .ejecting
        return [.send(Message(opcode: .noop, payload: ["ejecting": true]))]
    }

    private mutating func advance() -> [SessionCommand] {
        ejectPending ? eject() : startNext()
    }

    private func initializationInfo() -> Message {
        Message(opcode: .getInitializationInfo, payload: [
            "serverProtocolVersion": 1,
            "validExtensions": .array(Self.validExtensions),
            "passwordChallenge": .string(requiresPassword ? challenge : ""),
            "currentLibraryName": "KOSend",
            "currentLibraryUUID": .string(config.libraryUUID),
            "calibre_version": [8, 0, 0],
            "canSupportLpathChanges": true
        ])
    }

    private var requiresPassword: Bool {
        !(config.password ?? "").isEmpty
    }

    private mutating func close(_ reason: CloseReason, _ commands: [SessionCommand] = []) -> [SessionCommand] {
        let requeued = requeueInFlight()
        state = .closed(reason)
        return requeued + commands + [.close]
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
            return advance()
        case .awaitingKeepAlive:
            guard message.opcode == .ok else { return close(.protocolError) }
            state = .idle
            return advance()
        case .ejecting:
            return close(message.opcode == .ok ? .ejected : .protocolError)
        case .awaitingSendBookReply(let book):
            switch message.opcode {
            case .ok:
                state = .streaming(book)
                return [.stream(bookID: book.id, url: book.url, chunkSize: max(maxPacketLength, 1))]
            case .error:
                return [failure(book, message)] + advance()
            default:
                return close(.protocolError)
            }
        case .awaitingConfirmation(let book):
            switch message.opcode {
            case .ok:
                return [.update(bookID: book.id, .sent)] + advance()
            case .error:
                return [failure(book, message)] + advance()
            default:
                return close(.protocolError)
            }
        default:
            return close(.protocolError)
        }
    }

    private mutating func receiveInitInfo(_ message: Message) -> [SessionCommand] {
        guard message.opcode == .ok else { return close(.protocolError) }
        let payload = message.payload
        guard payload["versionOK"]?.boolValue == true else { return close(.versionMismatch) }
        if let password = config.password, requiresPassword,
           payload["passwordHash"]?.stringValue != PasswordHash.compute(password: password, challenge: challenge) {
            return close(.invalidPassword, [.send(Message(opcode: .displayMessage, payload: [
                "messageKind": 1, "message": "Invalid password"
            ]))])
        }
        acceptedExtensions = payload["acceptedExtensions"]?.arrayValue?.compactMap(\.stringValue) ?? []
        maxPacketLength = payload["maxBookContentPacketLen"]?.intValue ?? 4096
        deviceName = payload["deviceName"]?.stringValue ?? "KOReader"
        state = .awaitingDeviceInfo
        return [.send(Message(opcode: .getDeviceInformation, payload: [:]))]
    }

    private func isSendable(_ book: OutgoingBook) -> Bool {
        BookFileName.isAccepted(fileName: book.fileName, acceptedExtensions: acceptedExtensions)
    }

    private func failure(_ book: OutgoingBook, _ message: Message) -> SessionCommand {
        .update(bookID: book.id, .failed(message.payload["message"]?.stringValue ?? String(localized: "Unknown error")))
    }

    private mutating func startNext() -> [SessionCommand] {
        if batchTotal == 0 { batchTotal = pending.filter(isSendable).count }
        var commands: [SessionCommand] = []
        while !pending.isEmpty {
            let book = pending.removeFirst()
            guard isSendable(book) else {
                commands.append(.update(bookID: book.id, .failed(String(localized: "Format rejected by KOReader"))))
                continue
            }
            state = .awaitingSendBookReply(book)
            commands.append(.update(bookID: book.id, .sending))
            commands.append(.send(sendBook(book)))
            batchIndex += 1
            return commands
        }
        state = .idle
        batchIndex = 0
        batchTotal = 0
        return commands
    }

    private func sendBook(_ book: OutgoingBook) -> Message {
        let lpath = BookFileName.lpath(for: book.fileName)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return Message(opcode: .sendBook, payload: [
            "lpath": .string(lpath),
            "length": .int(book.length),
            "thisBook": .int(batchIndex),
            "totalBooks": .int(batchTotal),
            "willStreamBooks": true,
            "willStreamBinary": true,
            "wantsSendOkToSendbook": true,
            "canSupportLpathChanges": true,
            "metadata": [
                "title": .string(BookFileName.title(for: book.fileName)),
                "authors": [],
                "lpath": .string(lpath),
                "size": .int(book.length),
                "uuid": .string(book.id.uuidString.lowercased()),
                "last_modified": .string(formatter.string(from: book.lastModified))
            ]
        ])
    }
}
