public struct ListeningPorts: Sendable, Equatable {
    public var tcpPort: UInt16
    public var tcpPortIsPreferred: Bool
    public var discoveryPortIsPreferred: Bool

    public init(tcpPort: UInt16, tcpPortIsPreferred: Bool, discoveryPortIsPreferred: Bool) {
        self.tcpPort = tcpPort
        self.tcpPortIsPreferred = tcpPortIsPreferred
        self.discoveryPortIsPreferred = discoveryPortIsPreferred
    }
}

public struct ConnectionStatus: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case listenFailed(String)
        case connected(deviceName: String)
        case handshaking
        case passwordRefused
        case waiting
    }

    public enum Warning: Sendable, Equatable {
        case tcpPortTaken(actualPort: UInt16)
        case discoveryPortTaken
    }

    public let state: State
    public let warnings: [Warning]
    public let manualAddress: String?

    public init(phase: SessionPhase?, listenError: String?, listening: ListeningPorts?, address: String) {
        if let listenError {
            state = .listenFailed(listenError)
        } else {
            switch phase {
            case .connected(let deviceName): state = .connected(deviceName: deviceName)
            case .handshaking: state = .handshaking
            case .closed(.invalidPassword): state = .passwordRefused
            case .closed, nil: state = .waiting
            }
        }
        let awaitsReader = switch state {
        case .handshaking, .passwordRefused, .waiting: true
        case .listenFailed, .connected: false
        }
        manualAddress = awaitsReader && !address.isEmpty ? address : nil
        var warnings: [Warning] = []
        if awaitsReader, let listening {
            if !listening.tcpPortIsPreferred { warnings.append(.tcpPortTaken(actualPort: listening.tcpPort)) }
            if !listening.discoveryPortIsPreferred { warnings.append(.discoveryPortTaken) }
        }
        self.warnings = warnings
    }

    public var manualAddressText: String? {
        manualAddress.map { String(localized: "Manual address: \($0)") }
    }
}

extension ConnectionStatus.State {
    public var title: String {
        switch self {
        case .listenFailed: String(localized: "Cannot listen on the network")
        case .connected: String(localized: "E-reader connected")
        case .handshaking: String(localized: "Connecting…")
        case .passwordRefused: String(localized: "Password rejected")
        case .waiting: String(localized: "Waiting for the e-reader")
        }
    }

    public var detail: String? {
        switch self {
        case .listenFailed(let message): message
        case .connected(let deviceName): deviceName
        case .handshaking: nil
        case .passwordRefused: String(localized: "The e-reader's password does not match the one in Settings.")
        case .waiting: String(localized: "In KOReader: Calibre › Connect.")
        }
    }

    public var shortText: String {
        switch self {
        case .listenFailed: String(localized: "Network error")
        case .connected: String(localized: "Connected")
        case .handshaking: String(localized: "Connecting…")
        case .passwordRefused: String(localized: "Password rejected")
        case .waiting: String(localized: "Waiting for the e-reader")
        }
    }
}

extension ConnectionStatus.Warning {
    public var text: String {
        switch self {
        case .tcpPortTaken(let actualPort):
            String(localized: "Port 9090 is taken: KOSend uses port \(String(actualPort)). Enter the address manually in KOReader if needed.")
        case .discoveryPortTaken:
            String(localized: "Calibre seems to be open on this Mac with its wireless connection: KOReader may find it instead of KOSend. Close it, or enter the address manually.")
        }
    }
}
