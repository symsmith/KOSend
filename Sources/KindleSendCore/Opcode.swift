public enum Opcode: Int, Sendable {
    case ok = 0
    case setCalibreDeviceInfo = 1
    case getDeviceInformation = 3
    case freeSpace = 5
    case sendBook = 8
    case getInitializationInfo = 9
    case noop = 12
    case displayMessage = 17
    case error = 20
}
