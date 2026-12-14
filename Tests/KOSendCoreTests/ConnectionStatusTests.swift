import Testing
@testable import KOSendCore

private let freePorts = ListeningPorts(tcpPort: 9090, tcpPortIsPreferred: true, discoveryPortIsPreferred: true)
private let tcpTaken = ListeningPorts(tcpPort: 50123, tcpPortIsPreferred: false, discoveryPortIsPreferred: true)
private let discoveryTaken = ListeningPorts(tcpPort: 9090, tcpPortIsPreferred: true, discoveryPortIsPreferred: false)
private let bothTaken = ListeningPorts(tcpPort: 50123, tcpPortIsPreferred: false, discoveryPortIsPreferred: false)

@Test func listenErrorWinsOverPhase() {
    let status = ConnectionStatus(phase: .connected(deviceName: "K"), listenError: "boom", listening: bothTaken, address: "10.0.0.2:9090")
    #expect(status.state == .listenFailed("boom"))
    #expect(status.warnings.isEmpty)
    #expect(status.manualAddress == nil)
}

@Test func connectedIsMainStateDespitePortConflict() {
    let status = ConnectionStatus(phase: .connected(deviceName: "KOReader (PW5)"), listenError: nil, listening: bothTaken, address: "10.0.0.2:50123")
    #expect(status.state == .connected(deviceName: "KOReader (PW5)"))
    #expect(status.warnings.isEmpty)
    #expect(status.manualAddress == nil)
}

@Test func waitingWithFreePortsHasNoWarning() {
    let status = ConnectionStatus(phase: nil, listenError: nil, listening: freePorts, address: "10.0.0.2:9090")
    #expect(status.state == .waiting)
    #expect(status.warnings.isEmpty)
    #expect(status.manualAddress == "10.0.0.2:9090")
}

@Test func takenTCPPortIsAWarningWithTheActualPort() {
    let status = ConnectionStatus(phase: nil, listenError: nil, listening: tcpTaken, address: "10.0.0.2:50123")
    #expect(status.state == .waiting)
    #expect(status.warnings == [.tcpPortTaken(actualPort: 50123)])
    #expect(status.manualAddress == "10.0.0.2:50123")
}

@Test func takenDiscoveryPortIsAWarning() {
    let status = ConnectionStatus(phase: .closed(.ejected), listenError: nil, listening: discoveryTaken, address: "10.0.0.2:9090")
    #expect(status.state == .waiting)
    #expect(status.warnings == [.discoveryPortTaken])
}

@Test func bothConflictsAreReported() {
    let status = ConnectionStatus(phase: nil, listenError: nil, listening: bothTaken, address: "10.0.0.2:50123")
    #expect(status.warnings == [.tcpPortTaken(actualPort: 50123), .discoveryPortTaken])
}

@Test func handshakingKeepsManualAddressAndWarnings() {
    let status = ConnectionStatus(phase: .handshaking, listenError: nil, listening: discoveryTaken, address: "10.0.0.2:9090")
    #expect(status.state == .handshaking)
    #expect(status.warnings == [.discoveryPortTaken])
    #expect(status.manualAddress == "10.0.0.2:9090")
}

@Test func invalidPasswordIsRefusedWithManualAddress() {
    let status = ConnectionStatus(phase: .closed(.invalidPassword), listenError: nil, listening: freePorts, address: "10.0.0.2:9090")
    #expect(status.state == .passwordRefused)
    #expect(status.manualAddress == "10.0.0.2:9090")
}

@Test func notListeningYetIsWaitingWithoutAddressOrWarning() {
    let status = ConnectionStatus(phase: nil, listenError: nil, listening: nil, address: "")
    #expect(status.state == .waiting)
    #expect(status.warnings.isEmpty)
    #expect(status.manualAddress == nil)
    #expect(status.manualAddressText == nil)
}

@Test func manualAddressText() {
    let status = ConnectionStatus(phase: nil, listenError: nil, listening: freePorts, address: "10.0.0.2:9090")
    #expect(status.manualAddressText == "Adresse manuelle : 10.0.0.2:9090")
}

@Test func warningTexts() {
    #expect(ConnectionStatus.Warning.tcpPortTaken(actualPort: 50123).text
        == "Le port 9090 est pris : KOSend utilise le port 50123. Saisis l'adresse à la main dans KOReader si besoin.")
    #expect(ConnectionStatus.Warning.discoveryPortTaken.text
        == "Calibre semble ouvert sur ce Mac avec sa connexion sans fil : KOReader risque de le trouver à la place de KOSend. Ferme-la, ou saisis l'adresse à la main.")
}

@Test func stateTexts() {
    #expect(ConnectionStatus.State.waiting.title == "En attente de la liseuse")
    #expect(ConnectionStatus.State.waiting.detail == "Dans KOReader : Calibre › Connect.")
    #expect(ConnectionStatus.State.waiting.shortText == "En attente de la liseuse")
    #expect(ConnectionStatus.State.connected(deviceName: "K").title == "Liseuse connectée")
    #expect(ConnectionStatus.State.connected(deviceName: "K").detail == "K")
    #expect(ConnectionStatus.State.connected(deviceName: "K").shortText == "Connecté")
    #expect(ConnectionStatus.State.handshaking.title == "Connexion…")
    #expect(ConnectionStatus.State.handshaking.detail == nil)
    #expect(ConnectionStatus.State.passwordRefused.title == "Mot de passe refusé")
    #expect(ConnectionStatus.State.passwordRefused.detail == "Le mot de passe de la liseuse ne correspond pas à celui des Réglages.")
    #expect(ConnectionStatus.State.listenFailed("boom").title == "Impossible d'écouter le réseau")
    #expect(ConnectionStatus.State.listenFailed("boom").detail == "boom")
    #expect(ConnectionStatus.State.listenFailed("boom").shortText == "Erreur réseau")
}
