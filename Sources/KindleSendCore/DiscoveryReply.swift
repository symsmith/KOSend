public enum DiscoveryReply {
    public static let ports: [UInt16] = [54982, 48123, 39001, 44044, 59678]

    public static func text(hostname: String, tcpPort: UInt16) -> String {
        "calibre wireless device client (on \(hostname));0,\(tcpPort)"
    }
}
