import Foundation

/// Debug-only switches for screenshots. Accepts an environment variable or a
/// launch argument (`-OC_DEMO 1`), which is the reliable form in the simulator.
enum Demo {
  static var value: String? {
    #if DEBUG
    // Environment first, like screen: a value left in defaults is sticky and
    // makes captures and recordings unreliable.
    ProcessInfo.processInfo.environment["OC_DEMO"]
      ?? UserDefaults.standard.string(forKey: "OC_DEMO")
    #else
    nil
    #endif
  }

  static var isOn: Bool {
    #if DEBUG
    isFixtures || value == "1"
    #else
    false
    #endif
  }

  /// Fake sessions and no network, for clean screenshots and the promo.
  static var isFixtures: Bool {
    #if DEBUG
    value == "fixtures"
    #else
    false
    #endif
  }

  static var screen: String? {
    #if DEBUG
    // The environment wins: a value left in defaults from an earlier run is
    // sticky and makes capture loops unreliable.
    ProcessInfo.processInfo.environment["OC_DEMO_SCREEN"]
      ?? UserDefaults.standard.string(forKey: "OC_DEMO_SCREEN")
    #else
    nil
    #endif
  }
}
