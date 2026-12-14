import AppKit
import Foundation
import KindleSendCore
import Observation
import SystemConfiguration

@MainActor @Observable
final class AppModel {
    var queue = BookQueue() {
        didSet { updateDockBadge() }
    }
    var phase: SessionPhase?
    var listening: ListeningPorts?
    var listenError: String?

    var addressText: String {
        guard let listening, let address = Self.localIPv4Address() else { return "" }
        return "\(address):\(listening.tcpPort)"
    }

    var password: String {
        get { storedPassword ?? "" }
        set {
            let value = newValue.isEmpty ? nil : newValue
            storedPassword = value
            keychain.write(value)
            server.setPassword(value)
        }
    }

    @ObservationIgnored private let keychain = KeychainPasswordStore()
    @ObservationIgnored private var storedPassword: String?
    @ObservationIgnored private var server: CalibreServer!

    init() {
        let configuration = ServerConfiguration.standard(
            hostname: (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac"
        )
        storedPassword = keychain.read()
        server = CalibreServer(configuration: configuration) { [weak self] event in
            self?.handle(event)
        }
        server.setPassword(storedPassword)
    }

    func start() {
        server.start()
    }

    func add(urls: [URL]) {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let books = urls.compactMap { url -> OutgoingBook? in
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isDirectory != true,
                  let size = values.fileSize else { return nil }
            return OutgoingBook(
                url: url,
                fileName: url.lastPathComponent,
                length: size,
                lastModified: values.contentModificationDate ?? .now
            )
        }
        guard !books.isEmpty else { return }
        queue.add(books)
        server.enqueue(books)
    }

    func remove(_ id: UUID) {
        if queue.remove(id) {
            server.remove(id)
        }
    }

    func clearSent() {
        queue.clearSent()
    }

    func disconnect() {
        server.disconnect()
    }

    func shutdown() async {
        await server.shutdown()
    }

    private func handle(_ event: ServerEvent) {
        switch event {
        case .listening(let tcpPort, _, let tcpPortIsPreferred, let discoveryPortIsPreferred):
            listening = ListeningPorts(
                tcpPort: tcpPort,
                tcpPortIsPreferred: tcpPortIsPreferred,
                discoveryPortIsPreferred: discoveryPortIsPreferred
            )
            listenError = nil
        case .failedToListen(let message):
            listenError = message
        case .phase(let newPhase):
            phase = newPhase
        case .book(let id, let state):
            queue.apply(id, state)
        case .progress(let id, let value):
            queue.setProgress(id, value)
        }
    }

    private func updateDockBadge() {
        let pending = queue.pendingCount
        NSApp?.dockTile.badgeLabel = pending == 0 ? nil : String(pending)
    }

    private static func localIPv4Address() -> String? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(head) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            let flags = Int32(entry.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
                  let address = entry.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            if result == 0 { return String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
        }
        return nil
    }
}
