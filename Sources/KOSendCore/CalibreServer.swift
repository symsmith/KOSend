import Foundation
import Network

public struct ServerConfiguration: Sendable {
    public var preferredTCPPort: UInt16
    public var discoveryPorts: [UInt16]
    public var hostname: String
    public var libraryUUID: String

    public init(preferredTCPPort: UInt16, discoveryPorts: [UInt16], hostname: String, libraryUUID: String) {
        self.preferredTCPPort = preferredTCPPort
        self.discoveryPorts = discoveryPorts
        self.hostname = hostname
        self.libraryUUID = libraryUUID
    }

    public static func standard(hostname: String) -> ServerConfiguration {
        ServerConfiguration(
            preferredTCPPort: 9090,
            discoveryPorts: DiscoveryReply.ports,
            hostname: hostname,
            libraryUUID: libraryUUID(in: .standard)
        )
    }

    static func libraryUUID(in defaults: UserDefaults) -> String {
        let key = "libraryUUID"
        if let existing = defaults.string(forKey: key) { return existing }
        let created = UUID().uuidString
        defaults.set(created, forKey: key)
        return created
    }
}

public enum ServerEvent: Sendable, Equatable {
    case listening(tcpPort: UInt16, discoveryPort: UInt16?, tcpPortIsPreferred: Bool, discoveryPortIsPreferred: Bool)
    case failedToListen(String)
    case phase(SessionPhase)
    case book(UUID, BookState)
    case progress(UUID, Double)
}

@MainActor
public final class CalibreServer {
    private let configuration: ServerConfiguration
    private let onEvent: @MainActor (ServerEvent) -> Void
    private var password: String?
    private var waiting: [OutgoingBook] = []
    private var listener: NWListener?
    private var tcpPort: UInt16?
    private var responder: UDPDiscoveryResponder?
    private var session: Session?
    private var sessionEndWaiters: [CheckedContinuation<Void, Never>] = []

    public init(configuration: ServerConfiguration, onEvent: @escaping @MainActor (ServerEvent) -> Void) {
        self.configuration = configuration
        self.onEvent = onEvent
    }

    public func start() {
        guard listener == nil else { return }
        listen(on: NWEndpoint.Port(rawValue: configuration.preferredTCPPort) ?? .any)
    }

    public func setPassword(_ password: String?) {
        self.password = password
    }

    public func enqueue(_ books: [OutgoingBook]) {
        waiting.append(contentsOf: books)
        guard let session, session.isStarted else { return }
        feed(session, enqueueing: books)
    }

    public func remove(_ id: UUID) {
        waiting.removeAll { $0.id == id }
        guard let session, session.isStarted else { return }
        feed(.remove(id), to: session)
    }

    public func disconnect() {
        guard let session else { return }
        feed(.disconnectRequested, to: session)
    }

    public func shutdown() async {
        disconnect()
        if let session, !session.isClosed {
            let timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                self?.resumeSessionEndWaiters()
            }
            await withCheckedContinuation { sessionEndWaiters.append($0) }
            timeout.cancel()
        }
        stop()
    }

    private func stop() {
        if let session {
            session.timer?.invalidate()
            if !session.isClosing { session.connection.cancel() }
        }
        session = nil
        listener?.cancel()
        listener = nil
        tcpPort = nil
        responder?.stop()
        responder = nil
    }

    private func listen(on port: NWEndpoint.Port) {
        let listener: NWListener
        do {
            listener = try NWListener(using: .tcp, on: port)
        } catch {
            listenerFailed(on: port, error)
            return
        }
        self.listener = listener
        listener.newConnectionHandler = { [weak self, weak listener] connection in
            MainActor.assumeIsolated {
                guard let self, let listener, self.listener === listener else {
                    connection.cancel()
                    return
                }
                self.accept(connection)
            }
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            MainActor.assumeIsolated {
                guard let self, let listener, self.listener === listener else { return }
                self.listener(listener, changedTo: state, on: port)
            }
        }
        listener.start(queue: .main)
    }

    private func listener(_ listener: NWListener, changedTo state: NWListener.State, on port: NWEndpoint.Port) {
        switch state {
        case .ready:
            guard tcpPort == nil, let bound = listener.port?.rawValue else { return }
            becameReady(tcpPort: bound)
        case .failed(let error):
            listener.cancel()
            self.listener = nil
            if tcpPort == nil {
                listenerFailed(on: port, error)
            } else {
                onEvent(.failedToListen(error.localizedDescription))
            }
        default:
            break
        }
    }

    private func listenerFailed(on port: NWEndpoint.Port, _ error: any Error) {
        if port == .any {
            onEvent(.failedToListen(error.localizedDescription))
        } else {
            listen(on: .any)
        }
    }

    private func becameReady(tcpPort: UInt16) {
        self.tcpPort = tcpPort
        let text = DiscoveryReply.text(hostname: configuration.hostname, tcpPort: tcpPort)
        responder = UDPDiscoveryResponder(ports: configuration.discoveryPorts) { text }
        let discoveryPort = responder?.boundPort
        let preferred = configuration.preferredTCPPort
        onEvent(.listening(
            tcpPort: tcpPort,
            discoveryPort: discoveryPort,
            tcpPortIsPreferred: preferred == 0 || tcpPort == preferred,
            discoveryPortIsPreferred: discoveryPort != nil && discoveryPort == configuration.discoveryPorts.first
        ))
    }

    private func accept(_ connection: NWConnection) {
        if let current = session {
            feed(.replaced, to: current)
        }
        let session = Session(
            connection: connection,
            machine: SessionMachine(config: SessionConfig(password: password, libraryUUID: configuration.libraryUUID))
        )
        self.session = session
        connection.stateUpdateHandler = { [weak self, weak session] state in
            MainActor.assumeIsolated {
                guard let self, let session, self.session === session else { return }
                self.connection(of: session, changedTo: state)
            }
        }
        connection.start(queue: .main)
        onEvent(.phase(session.phase))
    }

    private func connection(of session: Session, changedTo state: NWConnection.State) {
        switch state {
        case .ready:
            begin(session)
        case .failed, .cancelled:
            feed(.connectionLost, to: session)
        default:
            break
        }
    }

    private func begin(_ session: Session) {
        guard !session.isStarted, !session.isClosed else { return }
        session.startedAt = ProcessInfo.processInfo.systemUptime
        let challenge = ISO8601DateFormatter().string(from: Date())
        feed(.connected(challenge: challenge), to: session)
        if !waiting.isEmpty {
            feed(session, enqueueing: waiting)
        }
        guard !session.isClosed else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self, weak session] _ in
            MainActor.assumeIsolated {
                guard let self, let session, self.session === session, let startedAt = session.startedAt else { return }
                self.feed(.tick(ProcessInfo.processInfo.systemUptime - startedAt), to: session)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        session.timer = timer
        receive(on: session)
    }

    private func receive(on session: Session) {
        session.connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self, weak session] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, let session, self.session === session else { return }
                self.received(data, isComplete: isComplete || error != nil, on: session)
            }
        }
    }

    private func received(_ data: Data?, isComplete: Bool, on session: Session) {
        if let data, !data.isEmpty {
            do {
                for message in try session.decoder.append(data) {
                    feed(.received(message), to: session)
                }
            } catch {
                feed(.connectionLost, to: session)
                return
            }
        }
        guard !session.isClosed else { return }
        if isComplete {
            feed(.connectionLost, to: session)
        } else {
            receive(on: session)
        }
    }

    private func feed(_ session: Session, enqueueing books: [OutgoingBook]) {
        let readable = books.compactMap(refreshedOrFailed)
        guard !readable.isEmpty else { return }
        for book in readable {
            session.books[book.id] = book
        }
        feed(.enqueue(readable), to: session)
    }

    private func refreshedOrFailed(_ book: OutgoingBook) -> OutgoingBook? {
        var url = book.url
        url.removeAllCachedResourceValues()
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isReadableKey, .fileSizeKey, .contentModificationDateKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              values.isRegularFile == true, values.isReadable == true,
              let size = values.fileSize else {
            waiting.removeAll { $0.id == book.id }
            onEvent(.book(book.id, .failed(String(localized: "Unreadable file"))))
            return nil
        }
        return OutgoingBook(
            id: book.id,
            url: book.url,
            fileName: book.fileName,
            length: size,
            lastModified: values.contentModificationDate ?? book.lastModified
        )
    }

    private func feed(_ event: SessionEvent, to session: Session) {
        let commands = session.machine.handle(event)
        for command in commands {
            execute(command, in: session)
        }
        publishPhase(of: session)
    }

    private func execute(_ command: SessionCommand, in session: Session) {
        switch command {
        case .send(let message):
            session.connection.send(content: MessageCodec.encode(message), completion: .contentProcessed { _ in })
        case .stream(let bookID, let url, let chunkSize):
            stream(bookID, from: url, chunkSize: chunkSize, in: session)
        case .close:
            closeConnection(of: session)
        case .update(let bookID, let state):
            switch state {
            case .sent, .failed:
                waiting.removeAll { $0.id == bookID }
            case .waiting, .sending:
                break
            }
            onEvent(.book(bookID, state))
        }
    }

    private func publishPhase(of session: Session) {
        let phase = session.machine.phase
        guard phase != session.phase else { return }
        session.phase = phase
        onEvent(.phase(phase))
        if case .closed = phase {
            session.timer?.invalidate()
            closeConnection(of: session)
            resumeSessionEndWaiters()
        }
    }

    private func closeConnection(of session: Session) {
        guard !session.isClosing else { return }
        session.isClosing = true
        let connection = session.connection
        // cancel() discards data still queued for sending, so the FIN goes out after it and cancel waits for it.
        connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func resumeSessionEndWaiters() {
        let waiters = sessionEndWaiters
        sessionEndWaiters = []
        for waiter in waiters {
            waiter.resume()
        }
    }

    private func stream(_ bookID: UUID, from url: URL, chunkSize: Int, in session: Session) {
        guard let length = session.books[bookID]?.length, let handle = try? FileHandle(forReadingFrom: url) else {
            feed(.bookUnreadable(bookID, String(localized: "Unreadable file")), to: session)
            return
        }
        sendNextChunk(of: BookStream(bookID: bookID, handle: handle, length: length, chunkSize: chunkSize), in: session)
    }

    private func sendNextChunk(of stream: BookStream, in session: Session) {
        guard self.session === session, !session.isClosed else {
            try? stream.handle.close()
            return
        }
        let remaining = stream.length - stream.written
        guard remaining > 0 else {
            try? stream.handle.close()
            feed(.bookDataWritten(stream.bookID), to: session)
            return
        }
        let chunk = (try? stream.handle.read(upToCount: min(stream.chunkSize, remaining))) ?? Data()
        guard !chunk.isEmpty else {
            try? stream.handle.close()
            feed(.bookUnreadable(stream.bookID, String(localized: "Unreadable file")), to: session)
            return
        }
        session.connection.send(content: chunk, completion: .contentProcessed { [weak self, weak session] error in
            MainActor.assumeIsolated {
                guard let self, let session, self.session === session, !session.isClosed else {
                    try? stream.handle.close()
                    return
                }
                guard error == nil else {
                    try? stream.handle.close()
                    self.feed(.connectionLost, to: session)
                    return
                }
                stream.written += chunk.count
                self.reportProgress(of: stream)
                self.sendNextChunk(of: stream, in: session)
            }
        })
    }

    private func reportProgress(of stream: BookStream) {
        let fraction = Double(stream.written) / Double(stream.length)
        let step = Int(fraction * 20)
        guard step > stream.reportedStep else { return }
        stream.reportedStep = step
        onEvent(.progress(stream.bookID, fraction))
    }
}

@MainActor
private final class Session {
    let connection: NWConnection
    var machine: SessionMachine
    var phase: SessionPhase
    var decoder = FrameDecoder()
    var books: [UUID: OutgoingBook] = [:]
    var startedAt: TimeInterval?
    var timer: Timer?
    var isClosing = false

    init(connection: NWConnection, machine: SessionMachine) {
        self.connection = connection
        self.machine = machine
        self.phase = machine.phase
    }

    var isStarted: Bool { startedAt != nil }

    var isClosed: Bool {
        if case .closed = phase { true } else { false }
    }
}

@MainActor
private final class BookStream {
    let bookID: UUID
    let handle: FileHandle
    let length: Int
    let chunkSize: Int
    var written = 0
    var reportedStep = 0

    init(bookID: UUID, handle: FileHandle, length: Int, chunkSize: Int) {
        self.bookID = bookID
        self.handle = handle
        self.length = length
        self.chunkSize = chunkSize
    }
}
