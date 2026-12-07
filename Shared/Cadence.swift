import Foundation

/// How often the Watch refreshes while a run is active. Idle and Low Power
/// Mode use a slower interval so the radio is not woken for nothing.
enum RefreshCadence: Int, CaseIterable, Codable, Sendable, Identifiable {
  case fifteen = 15
  case twentyFive = 25
  case thirty = 30

  var id: Int { rawValue }
  var label: String { "\(rawValue)s" }

  private static let key = "refresh.cadence"

  static var current: RefreshCadence {
    RefreshCadence(rawValue: UserDefaults.standard.integer(forKey: key)) ?? .twentyFive
  }

  static func save(_ cadence: RefreshCadence) {
    UserDefaults.standard.set(cadence.rawValue, forKey: key)
  }
}
