import Foundation

extension Notification.Name {
  /// A paired server arrived over WatchConnectivity.
  static let openCodeConfigChanged = Notification.Name("opencode.config.changed")

  /// The iPhone app changed the active refresh cadence.
  static let openCodeCadenceChanged = Notification.Name("opencode.cadence.changed")

  /// A notification tap wants a session opened.
  static let openCodeSessionRequested = Notification.Name("opencode.session.requested")
}
