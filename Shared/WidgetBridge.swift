import Foundation

/// What a complication needs to know without opening the app.
struct WatchGlance: Codable, Equatable, Sendable {
  var needsYou: Int = 0
  var working: Int = 0
  var topSessionID: String?
  var topTitle: String?
  var topRequest: String?
  var updatedAt: Date = .distantPast

  var isClear: Bool { needsYou == 0 && working == 0 }

  var headline: String {
    if needsYou == 1 { return "1 needs you" }
    if needsYou > 1 { return "\(needsYou) need you" }
    if working > 0 { return "\(working) working" }
    return "All clear"
  }
}

/// The Watch app and its WidgetKit extension share one container. The glance
/// record is small and contains no secret; the server config (including the
/// pairing token) is mirrored only so the complication can refresh on its own.
/// It stays inside the app's group container on the Watch.
enum WidgetBridge {
  static let appGroup = "group.com.jakedowns.ocwatch"
  private static let glanceKey = "watch.glance"
  private static let configKey = "watch.config"

  private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

  static func saveGlance(_ glance: WatchGlance) {
    guard let data = try? JSONEncoder().encode(glance) else { return }
    defaults?.set(data, forKey: glanceKey)
  }

  static func glance() -> WatchGlance {
    guard let data = defaults?.data(forKey: glanceKey),
          let glance = try? JSONDecoder().decode(WatchGlance.self, from: data) else {
      return WatchGlance()
    }
    return glance
  }

  static func saveConfig(_ config: ServerConfig) {
    guard let data = try? JSONEncoder().encode(config) else { return }
    defaults?.set(data, forKey: configKey)
  }

  static func config() -> ServerConfig? {
    guard let data = defaults?.data(forKey: configKey) else { return nil }
    return try? JSONDecoder().decode(ServerConfig.self, from: data)
  }

  static func clearConfig() {
    defaults?.removeObject(forKey: configKey)
  }
}
