import CryptoKit
import Foundation

public enum PasswordHash {
    public static func compute(password: String, challenge: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data((password + challenge).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
