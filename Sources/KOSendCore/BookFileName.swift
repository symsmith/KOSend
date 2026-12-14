public enum BookFileName {
    private static let forbidden: Set<Character> = ["/", "\\", ":", "?", "\"", "*", "<", ">", "|"]

    public static func lpath(for fileName: String) -> String {
        let replaced = String(fileName.map { character -> Character in
            if forbidden.contains(character) { return "_" }
            if character.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) { return "_" }
            return character
        })
        var result = Substring(replaced)
        while let last = result.last, last == "." || last == " " {
            result = result.dropLast()
        }
        return String(result)
    }

    public static func title(for fileName: String) -> String {
        guard let dot = fileName.lastIndex(of: ".") else { return fileName }
        return String(fileName[..<dot])
    }

    public static func isAccepted(fileName: String, acceptedExtensions: [String]) -> Bool {
        guard let dot = fileName.lastIndex(of: ".") else { return false }
        let ext = fileName[fileName.index(after: dot)...].lowercased()
        return acceptedExtensions.contains { $0.lowercased() == ext }
    }
}
