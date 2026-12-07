import Foundation
import WatchConnectivity

/// Receives the paired server the iPhone app hands over. The watch keeps its
/// own copy and talks to the server directly from then on.
@MainActor
final class WatchConfigReceiver: NSObject {
  static let shared = WatchConfigReceiver()
  private var session: WCSession? { WCSession.isSupported() ? .default : nil }

  func activate() {
    guard let session else { return }
    session.delegate = self
    if session.activationState == .notActivated {
      session.activate()
    }
  }

  func requestFromPhone() {
    guard let session, session.isReachable else { return }
    session.sendMessage(["request": "config"], replyHandler: nil)
  }

  private func adopt(_ data: Data) {
    guard let config = try? JSONDecoder().decode(ServerConfig.self, from: data) else { return }
    ServerStore.save(config)
    NotificationCenter.default.post(name: .openCodeConfigChanged, object: nil)
  }
}

extension WatchConfigReceiver: WCSessionDelegate {
  nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {}

  nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
    guard let data = applicationContext["config"] as? Data else { return }
    Task { @MainActor in self.adopt(data) }
  }

  nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    guard let data = userInfo["config"] as? Data else { return }
    Task { @MainActor in self.adopt(data) }
  }

  nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    guard let data = message["config"] as? Data else { return }
    Task { @MainActor in self.adopt(data) }
  }
}
