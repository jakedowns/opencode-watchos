import Foundation
import Security

/// Persists one paired server: name and addresses in defaults, the token in
/// the keychain. The iPhone app writes it, WatchConnectivity carries it, and
/// the watch app writes its own copy on arrival.
enum ServerStore {
  private static let defaultsKey = "opencode.server"
  private static let service = "ai.opencode.watch"
  private static let account = "server-token"

  static func load() -> ServerConfig? {
    guard let data = UserDefaults.standard.data(forKey: defaultsKey),
          var config = try? JSONDecoder().decode(ServerConfig.self, from: data) else { return nil }
    config.token = (try? readToken()) ?? config.token
    return config
  }

  static func save(_ config: ServerConfig) {
    var stored = config
    stored.token = ""
    if let data = try? JSONEncoder().encode(stored) {
      UserDefaults.standard.set(data, forKey: defaultsKey)
    }
    _ = try? writeToken(config.token)
  }

  static func clear() {
    UserDefaults.standard.removeObject(forKey: defaultsKey)
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    SecItemDelete(query as CFDictionary)
  }

  private static func readToken() throws -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
          let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  @discardableResult
  private static func writeToken(_ token: String) throws -> Bool {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    let attributes: [String: Any] = [kSecValueData as String: Data(token.utf8)]
    if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecSuccess { return true }
    var insert = query
    insert[kSecValueData as String] = Data(token.utf8)
    insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
  }
}
