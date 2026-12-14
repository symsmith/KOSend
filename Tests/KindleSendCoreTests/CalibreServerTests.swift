import Foundation
import Testing
@testable import KindleSendCore

@Suite(.serialized) @MainActor
struct CalibreServerTests {
    @Test(.timeLimit(.minutes(1)))
    func sendsBookToFakeKOReader() async throws {
        let fixture = try await ServerFixture()
        let url = try fixture.writeFile("Dune.epub", bytes: 50_000)
        fixture.server.enqueue([fixture.outgoing(url)])
        let client = FakeKOReaderClient()
        let port = try await client.discover(port: fixture.discoveryPort)
        try await client.connect(port: port)
        try await fixture.waitFor(.book(fixture.lastID, .sent))
        #expect(client.receivedFiles["Dune.epub"] == (try Data(contentsOf: url)))
        #expect(fixture.events.contains(.progress(fixture.lastID, 1)))
        #expect(fixture.events.filter { if case .progress = $0 { true } else { false } }.count <= 20)
    }

    @Test(.timeLimit(.minutes(1)))
    func clientErrorMarksBookFailed() async throws {
        let fixture = try await ServerFixture()
        let url = try fixture.writeFile("bad.epub", bytes: 10)
        fixture.server.enqueue([fixture.outgoing(url)])
        let client = FakeKOReaderClient()
        try await client.connect(port: try await client.discover(port: fixture.discoveryPort))
        try await fixture.waitFor(.book(fixture.lastID, .failed("Invalid file name")))
    }

    @Test(.timeLimit(.minutes(1)))
    func reconnectionReplacesSilentSession() async throws {
        let fixture = try await ServerFixture()
        let first = FakeKOReaderClient()
        let port = try await first.discover(port: fixture.discoveryPort)
        try await first.connect(port: port)
        try await fixture.waitForConnected()
        first.dropWithoutClosing()
        let url = try fixture.writeFile("Later.epub", bytes: 1_000)
        fixture.server.enqueue([fixture.outgoing(url)])
        let second = FakeKOReaderClient()
        try await second.connect(port: port)
        try await fixture.waitFor(.book(fixture.lastID, .sent))
        #expect(second.receivedFiles["Later.epub"]?.count == 1_000)
        #expect(fixture.events.contains(.phase(.closed(.replaced))))
    }

    @Test(.timeLimit(.minutes(1)))
    func missingFileFailsWithoutEndingSession() async throws {
        let fixture = try await ServerFixture()
        let url = try fixture.writeFile("Gone.epub", bytes: 10)
        fixture.server.enqueue([fixture.outgoing(url)])
        let goneID = fixture.lastID
        try FileManager.default.removeItem(at: url)
        let client = FakeKOReaderClient()
        try await client.connect(port: try await client.discover(port: fixture.discoveryPort))
        try await fixture.waitFor(.book(goneID, .failed("Fichier illisible")))
        try await fixture.waitForConnected()
        let later = try fixture.writeFile("Later.epub", bytes: 100)
        fixture.server.enqueue([fixture.outgoing(later)])
        try await fixture.waitFor(.book(fixture.lastID, .sent))
        #expect(client.receivedFiles["Later.epub"]?.count == 100)
        #expect(client.receivedFiles["Gone.epub"] == nil)
        #expect(!fixture.events.contains { if case .phase(.closed) = $0 { true } else { false } }, "\(fixture.events)")
    }

    @Test(.timeLimit(.minutes(1)))
    func fileThatGrewIsSentAtItsCurrentSize() async throws {
        let fixture = try await ServerFixture()
        let url = try fixture.writeFile("Grew.epub", bytes: 1_000)
        fixture.server.enqueue([fixture.outgoing(url)])
        let grown = try fixture.writeFile("Grew.epub", bytes: 3_000)
        let client = FakeKOReaderClient()
        try await client.connect(port: try await client.discover(port: fixture.discoveryPort))
        try await fixture.waitFor(.book(fixture.lastID, .sent))
        #expect(client.receivedFiles["Grew.epub"] == (try Data(contentsOf: grown)))
    }

    @Test(.timeLimit(.minutes(1)))
    func noProgressAfterDisconnectMidStream() async throws {
        let fixture = try await ServerFixture()
        let url = try fixture.writeFile("Big.epub", bytes: 20_000)
        fixture.server.enqueue([fixture.outgoing(url)])
        let server = fixture.server
        var requested = false
        fixture.observe { event in
            guard case .progress = event, !requested else { return }
            requested = true
            DispatchQueue.main.async { MainActor.assumeIsolated { server.disconnect() } }
        }
        let client = FakeKOReaderClient()
        try await client.connect(port: try await client.discover(port: fixture.discoveryPort))
        try await fixture.waitFor(.phase(.closed(.ejected)))
        await client.finished()
        let closedIndex = try #require(fixture.events.firstIndex(of: .phase(.closed(.ejected))))
        let late = fixture.events[closedIndex...].filter { if case .progress = $0 { true } else { false } }
        #expect(late.isEmpty, "\(fixture.events)")
        #expect(fixture.events.contains(.book(fixture.lastID, .waiting)))
    }

    @Test(.timeLimit(.minutes(1)))
    func shutdownEjectsConnectedClient() async throws {
        let fixture = try await ServerFixture()
        let client = FakeKOReaderClient()
        try await client.connect(port: try await client.discover(port: fixture.discoveryPort))
        try await fixture.waitForConnected()
        await fixture.server.shutdown()
        #expect(fixture.events.last == .phase(.closed(.ejected)))
    }

    @Test(.timeLimit(.minutes(1)))
    func wrongPasswordIsToldToClientBeforeClosing() async throws {
        let fixture = try await ServerFixture()
        fixture.server.setPassword("secret")
        let client = FakeKOReaderClient()
        client.password = "wrong"
        try await client.connect(port: try await client.discover(port: fixture.discoveryPort))
        try await fixture.waitFor(.phase(.closed(.invalidPassword)))
        await client.finished()
        #expect(client.displayedMessages == ["Mot de passe invalide"])
    }

    @Test(.timeLimit(.minutes(1)))
    func rightPasswordConnects() async throws {
        let fixture = try await ServerFixture()
        fixture.server.setPassword("secret")
        let client = FakeKOReaderClient()
        client.password = "secret"
        try await client.connect(port: try await client.discover(port: fixture.discoveryPort))
        try await fixture.waitForConnected()
    }

    @Test(.timeLimit(.minutes(1)))
    func takenPortsAreReportedAsNotPreferred() async throws {
        let tcp = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        let udp = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        defer { close(tcp); close(udp) }
        #expect(bindSocket(tcp, port: 0) && listen(tcp, 1) == 0)
        #expect(bindSocket(udp, port: 0))
        let takenTCP = localPort(of: tcp)
        let takenUDP = localPort(of: udp)
        let freeUDP = try freeUDPPort()
        let fixture = try await ServerFixture(preferredTCPPort: takenTCP, discoveryPorts: [takenUDP, freeUDP])
        guard case .listening(let tcpPort, let discoveryPort, let tcpPortIsPreferred, let discoveryPortIsPreferred) = fixture.events.first else {
            Issue.record("no listening event: \(fixture.events)")
            return
        }
        #expect(tcpPort != takenTCP)
        #expect(discoveryPort == freeUDP)
        #expect(!tcpPortIsPreferred)
        #expect(!discoveryPortIsPreferred)
    }

    @Test(.timeLimit(.minutes(1)))
    func takenTCPPortAloneKeepsPreferredDiscoveryPort() async throws {
        let tcp = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        defer { close(tcp) }
        #expect(bindSocket(tcp, port: 0) && listen(tcp, 1) == 0)
        let takenTCP = localPort(of: tcp)
        let fixture = try await ServerFixture(preferredTCPPort: takenTCP)
        #expect(fixture.tcpPort != takenTCP)
        #expect(fixture.events.first == .listening(
            tcpPort: fixture.tcpPort, discoveryPort: fixture.discoveryPort, tcpPortIsPreferred: false, discoveryPortIsPreferred: true
        ))
    }

    @Test(.timeLimit(.minutes(1)))
    func noFreeDiscoveryPortStillListensOnTCP() async throws {
        let udp = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        defer { close(udp) }
        #expect(bindSocket(udp, port: 0))
        let fixture = try await ServerFixture(discoveryPorts: [localPort(of: udp)])
        #expect(fixture.events.first == .listening(tcpPort: fixture.tcpPort, discoveryPort: nil, tcpPortIsPreferred: true, discoveryPortIsPreferred: false))
        #expect(fixture.tcpPort != 0)
    }

    @Test(.timeLimit(.minutes(1)))
    func freePortsArePreferred() async throws {
        let fixture = try await ServerFixture()
        #expect(fixture.events.first == .listening(tcpPort: fixture.tcpPort, discoveryPort: fixture.discoveryPort, tcpPortIsPreferred: true, discoveryPortIsPreferred: true))
    }

    @Test func libraryUUIDIsCreatedOnceAndKept() throws {
        let suite = "KindleSendTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = ServerConfiguration.libraryUUID(in: defaults)
        #expect(UUID(uuidString: first) != nil)
        #expect(ServerConfiguration.libraryUUID(in: defaults) == first)
    }
}

struct WaitTimeout: Error, CustomStringConvertible {
    let events: [ServerEvent]
    var description: String { "timed out after 10 s; events: \(events)" }
}

@MainActor
final class EventLog {
    private struct Waiter {
        let id: UUID
        let predicate: (ServerEvent) -> Bool
        let continuation: CheckedContinuation<Void, any Error>
        let timeout: Task<Void, Never>
    }

    private(set) var events: [ServerEvent] = []
    var observer: ((ServerEvent) -> Void)?
    private var waiters: [Waiter] = []

    func record(_ event: ServerEvent) {
        events.append(event)
        observer?(event)
        let matched = waiters.filter { $0.predicate(event) }
        waiters.removeAll { $0.predicate(event) }
        for waiter in matched {
            waiter.timeout.cancel()
            waiter.continuation.resume()
        }
    }

    func waitUntil(_ predicate: @escaping (ServerEvent) -> Bool) async throws {
        if events.contains(where: predicate) { return }
        let id = UUID()
        try await withCheckedThrowingContinuation { continuation in
            let timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { return }
                self?.expire(id)
            }
            waiters.append(Waiter(id: id, predicate: predicate, continuation: continuation, timeout: timeout))
        }
    }

    private func expire(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: WaitTimeout(events: events))
    }
}

@MainActor
final class ServerFixture {
    let server: CalibreServer
    let directory: URL
    private let log = EventLog()
    private(set) var lastID = UUID()
    private(set) var discoveryPort: UInt16 = 0
    private(set) var tcpPort: UInt16 = 0

    var events: [ServerEvent] { log.events }

    func observe(_ observer: @escaping (ServerEvent) -> Void) {
        log.observer = observer
    }

    init(preferredTCPPort: UInt16 = 0, discoveryPorts: [UInt16]? = nil) async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("KindleSendTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let configuration = ServerConfiguration(
            preferredTCPPort: preferredTCPPort,
            discoveryPorts: try discoveryPorts ?? [freeUDPPort()],
            hostname: "test-host",
            libraryUUID: "00000000-0000-0000-0000-000000000001"
        )
        let log = log
        server = CalibreServer(configuration: configuration) { log.record($0) }
        server.start()
        try await log.waitUntil { if case .listening = $0 { true } else { false } }
        if case .listening(let tcp, let discovery, _, _) = log.events.first {
            tcpPort = tcp
            discoveryPort = discovery ?? 0
        }
    }

    deinit {
        let server = server
        let directory = directory
        Task { @MainActor in
            await server.shutdown()
            try? FileManager.default.removeItem(at: directory)
        }
    }

    func writeFile(_ name: String, bytes: Int) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data((0..<bytes).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) }).write(to: url)
        return url
    }

    func outgoing(_ url: URL) -> OutgoingBook {
        let length = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let book = OutgoingBook(url: url, fileName: url.lastPathComponent, length: length, lastModified: Date())
        lastID = book.id
        return book
    }

    func waitFor(_ event: ServerEvent) async throws {
        try await log.waitUntil { $0 == event }
    }

    func waitForConnected() async throws {
        try await log.waitUntil { if case .phase(.connected) = $0 { true } else { false } }
    }
}

func freeUDPPort() throws -> UInt16 {
    let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
    guard fd >= 0, bindSocket(fd, port: 0) else { throw FakeClientError.socket(errno) }
    defer { close(fd) }
    return localPort(of: fd)
}
