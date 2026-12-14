import Foundation

final class UDPDiscoveryResponder: @unchecked Sendable {
    let boundPort: UInt16
    private let source: any DispatchSourceRead

    init?(ports: [UInt16], reply: @escaping @Sendable () -> String) {
        guard let (fd, port) = Self.bindFirstFree(ports) else { return nil }
        boundPort = port
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue(label: "KindleSend.discovery"))
        source.setEventHandler { Self.answer(fd: fd, reply: reply) }
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    deinit {
        source.cancel()
    }

    func stop() {
        source.cancel()
    }

    private static func bindFirstFree(_ ports: [UInt16]) -> (Int32, UInt16)? {
        for port in ports {
            let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
            guard fd >= 0 else { continue }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = port.bigEndian
            address.sin_addr.s_addr = INADDR_ANY
            let bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
                }
            }
            guard bound, fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) == 0 else {
                close(fd)
                continue
            }
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            _ = withUnsafeMutablePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
            }
            return (fd, UInt16(bigEndian: address.sin_port))
        }
        return nil
    }

    private static func answer(fd: Int32, reply: @Sendable () -> String) {
        var datagram = [UInt8](repeating: 0, count: 512)
        var sender = sockaddr_storage()
        var senderLength = socklen_t(MemoryLayout<sockaddr_storage>.size)
        let received = withUnsafeMutablePointer(to: &sender) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                recvfrom(fd, &datagram, datagram.count, 0, $0, &senderLength)
            }
        }
        guard received >= 0 else { return }
        let text = Array(reply().utf8)
        _ = withUnsafePointer(to: &sender) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, text, text.count, 0, $0, senderLength)
            }
        }
    }
}
