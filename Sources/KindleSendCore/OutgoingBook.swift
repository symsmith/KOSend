import Foundation

public struct OutgoingBook: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let url: URL
    public let fileName: String
    public let length: Int
    public let lastModified: Date

    public init(id: UUID = UUID(), url: URL, fileName: String, length: Int, lastModified: Date) {
        self.id = id
        self.url = url
        self.fileName = fileName
        self.length = length
        self.lastModified = lastModified
    }
}
