import Observation
import SwiftUI

/// One accent colour for the iPhone app, the Watch app and the complication.
/// Stored as a hex string so it survives WatchConnectivity and the widget's
/// app group unchanged.
enum AccentTheme {
  static let defaultHex = "#FAB283"
  static let presets = ["#FAB283", "#F5C542", "#7ED9A7", "#6FC3F7", "#B49CFF", "#FF8FA3", "#FF6B6B", "#E6E6E6"]

  private static let key = "app.accent.v1"
  private static let group = "group.com.jakedowns.ocwatch"

  private static var groupDefaults: UserDefaults? { UserDefaults(suiteName: group) }

  static var hex: String {
    groupDefaults?.string(forKey: key)
      ?? UserDefaults.standard.string(forKey: key)
      ?? defaultHex
  }

  static func save(_ value: String) {
    let hex = value.uppercased()
    UserDefaults.standard.set(hex, forKey: key)
    groupDefaults?.set(hex, forKey: key)
  }

  static func reset() {
    UserDefaults.standard.removeObject(forKey: key)
    groupDefaults?.removeObject(forKey: key)
  }

  /// A colour at a fixed, readable saturation/brightness for a given hue.
  /// watchOS has no ColorPicker, so the Watch drives this with a slider.
  static func hex(hue: Double, saturation: Double = 0.55, brightness: Double = 0.98) -> String {
    let color = UIColor(hue: CGFloat(hue), saturation: CGFloat(saturation), brightness: CGFloat(brightness), alpha: 1)
    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
    color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
    return String(format: "#%02X%02X%02X", Int(red * 255), Int(green * 255), Int(blue * 255))
  }

  static func hue(of hex: String) -> Double {
    var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
    guard UIColor(Color(hex: hex)).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
      return 0.08
    }
    return Double(hue)
  }

  static func hex(from color: Color) -> String {
    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
    guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
      return defaultHex
    }
    return String(format: "#%02X%02X%02X", Int(red * 255), Int(green * 255), Int(blue * 255))
  }
}

/// Observed by SwiftUI. Reading the accent inside a view body — which every
/// screen already does — subscribes that screen to changes, so a new colour
/// repaints immediately without rebuilding the view tree.
@MainActor
@Observable
final class AccentStore {
  static let shared = AccentStore()

  private(set) var hex: String

  private init() {
    #if DEBUG
    if let forced = ProcessInfo.processInfo.environment["OC_ACCENT"], !forced.isEmpty {
      // Screenshot and promo captures must not depend on leftover prefs.
      hex = forced.uppercased()
      return
    }
    #endif
    hex = AccentTheme.hex
  }

  var color: Color { Color(hex: hex) }

  func set(_ value: String) {
    let normalized = value.uppercased()
    guard normalized != hex else { return }
    hex = normalized
    AccentTheme.save(normalized)
  }

  func reset() {
    AccentTheme.reset()
    hex = AccentTheme.defaultHex
  }
}

extension Color {
  init(hex: String) {
    var value = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if value.hasPrefix("#") { value.removeFirst() }
    var raw: UInt64 = 0
    Scanner(string: value).scanHexInt64(&raw)
    if value.count == 6 {
      self.init(
        red: Double((raw >> 16) & 0xFF) / 255,
        green: Double((raw >> 8) & 0xFF) / 255,
        blue: Double(raw & 0xFF) / 255
      )
    } else {
      self.init(red: 0.9804, green: 0.698, blue: 0.5137)
    }
  }
}