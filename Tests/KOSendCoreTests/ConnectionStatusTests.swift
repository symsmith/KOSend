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
    #expect(status.manualAddressText == "Manual address: 10.0.0.2:9090")
}

@Test func warningTexts() {
    #expect(ConnectionStatus.Warning.tcpPortTaken(actualPort: 50123).text
        == "Port 9090 is taken: KOSend uses port 50123. Enter the address manually in KOReader if needed.")
    #expect(ConnectionStatus.Warning.discoveryPortTaken.text
        == "Calibre seems to be open on this Mac with its wireless connection: KOReader may find it instead of KOSend. Close it, or enter the address manually.")
}

@Test func stateTexts() {
    #expect(ConnectionStatus.State.waiting.title == "Waiting for the e-reader")
    #expect(ConnectionStatus.State.waiting.detail == "In KOReader: Calibre › Connect.")
    #expect(ConnectionStatus.State.waiting.shortText == "Waiting for the e-reader")
    #expect(ConnectionStatus.State.connected(deviceName: "K").title == "E-reader connected")
    #expect(ConnectionStatus.State.connected(deviceName: "K").detail == "K")
    #expect(ConnectionStatus.State.connected(deviceName: "K").shortText == "Connected")
    #expect(ConnectionStatus.State.handshaking.title == "Connecting…")
    #expect(ConnectionStatus.State.handshaking.detail == nil)
    #expect(ConnectionStatus.State.passwordRefused.title == "Password rejected")
    #expect(ConnectionStatus.State.passwordRefused.detail == "The e-reader's password does not match the one in Settings.")
    #expect(ConnectionStatus.State.listenFailed("boom").title == "Cannot listen on the network")
    #expect(ConnectionStatus.State.listenFailed("boom").detail == "boom")
    #expect(ConnectionStatus.State.listenFailed("boom").shortText == "Network error")
}
