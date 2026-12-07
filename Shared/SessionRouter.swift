import Foundation

/// A notification tap asks the app to open one session. The id is held here
/// until RootView has loaded its snapshot, so a cold launch still lands on it.
@MainActor
final class SessionRouter {
  static let shared = SessionRouter()
  private var pending: String?

  func route(_ sessionID: String) {
    guard sessionID != "global", !sessionID.isEmpty else { return }
    pending = sessionID
    NotificationCenter.default.post(name: .openCodeSessionRequested, object: nil)
  }

  func take() -> String? {
    defer { pending = nil }
    return pending
  }
}
