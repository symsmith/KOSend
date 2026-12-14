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
        manualAddress.map { "Adresse manuelle : \($0)" }
    }
}

extension ConnectionStatus.State {
    public var title: String {
        switch self {
        case .listenFailed: "Impossible d'écouter le réseau"
        case .connected: "Liseuse connectée"
        case .handshaking: "Connexion…"
        case .passwordRefused: "Mot de passe refusé"
        case .waiting: "En attente de la liseuse"
        }
    }

    public var detail: String? {
        switch self {
        case .listenFailed(let message): message
        case .connected(let deviceName): deviceName
        case .handshaking: nil
        case .passwordRefused: "Le mot de passe de la liseuse ne correspond pas à celui des Réglages."
        case .waiting: "Dans KOReader : Calibre › Connect."
        }
    }

    public var shortText: String {
        switch self {
        case .listenFailed: "Erreur réseau"
        case .connected: "Connecté"
        case .handshaking: "Connexion…"
        case .passwordRefused: "Mot de passe refusé"
        case .waiting: "En attente de la liseuse"
        }
    }
}

extension ConnectionStatus.Warning {
    public var text: String {
        switch self {
        case .tcpPortTaken(let actualPort):
            "Le port 9090 est pris : KOSend utilise le port \(actualPort). Saisis l'adresse à la main dans KOReader si besoin."
        case .discoveryPortTaken:
            "Calibre semble ouvert sur ce Mac avec sa connexion sans fil : KOReader risque de le trouver à la place de KOSend. Ferme-la, ou saisis l'adresse à la main."
        }
    }
}
