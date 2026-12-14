import Foundation
import Security

struct KeychainPasswordStore {
    private let service = "KindleSend"
    private let account = "calibre-wireless"

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    func read() -> String? {
        var request = query
        request[kSecReturnData] = true
        request[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ password: String?) {
        SecItemDelete(query as CFDictionary)
        guard let password, let data = password.data(using: .utf8) else { return }
        var item = query
        item[kSecValueData] = data
        SecItemAdd(item as CFDictionary, nil)
    }
}
