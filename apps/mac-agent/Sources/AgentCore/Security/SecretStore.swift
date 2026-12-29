import Foundation
import Security

package protocol SecretStore: Sendable {
    func load() throws -> Data?
    func save(_ data: Data) throws
}

/// Dispositivos e tokens ficam no Keychain, só neste Mac e só com a sessão desbloqueada.
package struct KeychainStore: SecretStore {
    package struct Failure: Error, CustomStringConvertible {
        let status: OSStatus
        package var description: String {
            SecCopyErrorMessageString(status, nil) as String? ?? "Keychain: erro \(status)"
        }
    }

    private let service: String
    private let account: String

    package init(service: String = "app.remotemac.agent", account: String = "paired-devices") {
        self.service = service
        self.account = account
    }

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    package func load() throws -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        default: throw Failure(status: status)
        }
    }

    package func save(_ data: Data) throws {
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            let item = query.merging([
                kSecValueData: data,
                kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                kSecAttrLabel: "Remote Mac",
            ]) { $1 }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    package func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
