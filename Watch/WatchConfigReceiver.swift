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

  /// Hands the latest failure log to the phone. Queued when the phone is away
  /// and delivered the next time the Watch app is reachable.
  /// Hands the Watch's APNs token to the iPhone. The token is not a secret,
  /// but it is unique to this Watch and APNs environment.
  func sendPushToken(_ token: String) {
    guard let session, session.activationState == .activated else { return }
    let payload: [String: Any] = [
      "pushToken": token,
      "pushTopic": Bundle.main.bundleIdentifier ?? "",
    ]
    if session.isReachable {
      session.sendMessage(payload, replyHandler: nil)
    }
    session.transferUserInfo(payload)
  }

  /// The Watch picked a colour; the iPhone adopts it so both screens match.
  func sendAccent(_ hex: String) {
    guard let session, session.activationState == .activated else { return }
    let payload: [String: Any] = ["accent": hex]
    if session.isReachable {
      session.sendMessage(payload, replyHandler: nil)
    }
    session.transferUserInfo(payload)
  }

  func sendEvents(_ events: [WatchEvent]) {
    guard let session, session.activationState == .activated,
          let data = try? JSONEncoder().encode(Array(events.prefix(50))) else { return }
    let payload: [String: Any] = ["watchLog": data]
    try? session.updateApplicationContext(payload)
    session.transferUserInfo(payload)
  }

  private func adopt(_ data: Data) {
    guard let config = try? JSONDecoder().decode(ServerConfig.self, from: data) else { return }
    ServerStore.save(config)
    NotificationCenter.default.post(name: .openCodeConfigChanged, object: nil)
  }

  private func adoptAccent(_ hex: String) {
    AccentStore.shared.set(hex)
  }

  private func adoptCadence(_ seconds: Int) {
    guard let cadence = RefreshCadence(rawValue: seconds) else { return }
    RefreshCadence.save(cadence)
    NotificationCenter.default.post(name: .openCodeCadenceChanged, object: nil)
  }
}

extension WatchConfigReceiver: WCSessionDelegate {
  nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
    guard activationState == .activated else { return }
    Task { @MainActor in self.sendEvents(WatchEventLog.load()) }
  }

  nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
    let data = applicationContext["config"] as? Data
    let cadence = applicationContext["cadence"] as? Int
    let accent = applicationContext["accent"] as? String
    Task { @MainActor in
      if let data { self.adopt(data) }
      if let cadence { self.adoptCadence(cadence) }
      if let accent { self.adoptAccent(accent) }
    }
  }

  nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    let data = userInfo["config"] as? Data
    let cadence = userInfo["cadence"] as? Int
    let accent = userInfo["accent"] as? String
    Task { @MainActor in
      if let data { self.adopt(data) }
      if let cadence { self.adoptCadence(cadence) }
      if let accent { self.adoptAccent(accent) }
    }
  }

  /// The iPhone lost its copy (reinstall, new phone, accidental unpair) and
  /// asked for this Watch's config. Answered over a transient message, so the
  /// token is never queued or persisted by WatchConnectivity.
  nonisolated func session(
    _ session: WCSession,
    didReceiveMessage message: [String: Any],
    replyHandler: @escaping ([String: Any]) -> Void
  ) {
    guard message["request"] as? String == "watchConfig" else {
      replyHandler(["error": "unknown request"])
      return
    }
    // Answered on WatchConnectivity's own queue: ServerStore is just defaults
    // plus the Keychain, and hopping to the main actor would make the reply
    // handler a cross-actor send (and reintroduce the isolation trap).
    guard let config = ServerStore.load(),
          let data = try? JSONEncoder().encode(config) else {
      replyHandler(["error": "no config"])
      return
    }
    replyHandler(["config": data])
  }

  nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    let data = message["config"] as? Data
    let cadence = message["cadence"] as? Int
    let accent = message["accent"] as? String
    Task { @MainActor in
      if let data { self.adopt(data) }
      if let cadence { self.adoptCadence(cadence) }
      if let accent { self.adoptAccent(accent) }
    }
  }
}
