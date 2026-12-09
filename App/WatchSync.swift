import Foundation
import WatchConnectivity

struct WatchState: Equatable, Sendable {
  var supported = false
  var paired = false
  var installed = false
  var reachable = false
  var activationError: String?
  var lastContextAt: Date?

  var summary: String {
    if !supported { return "WatchConnectivity isn’t available here" }
    if let activationError { return activationError }
    if !paired { return "No Apple Watch paired to this iPhone" }
    if !installed { return "Install OpenWatch on your Watch" }
    if reachable { return "Watch is connected" }
    return "Watch will sync when it’s nearby"
  }
}

@MainActor
final class WatchSync: NSObject {
  private(set) var state = WatchState()
  var onChange: ((WatchState) -> Void)?
  var onEvents: (([WatchEvent]) -> Void)?
  var onPushToken: ((String) -> Void)?
  var onAccent: ((String) -> Void)?
  var snapshotProvider: (() async -> Data?)?
  private var pending: ServerConfig?
  private var session: WCSession? { WCSession.isSupported() ? .default : nil }

  func activate() {
    guard let session else { return }
    session.delegate = self
    if session.activationState == .notActivated {
      session.activate()
    }
    refresh()
  }

  /// Asks the Watch for the config it is still running on. Nonisolated for the
  /// same reason as PhoneRelay: WatchConnectivity calls the reply handler on
  /// its own queue, and a main-actor closure would trap there.
  nonisolated func requestConfig() async -> ServerConfig? {
    guard WCSession.isSupported() else { return nil }
    let session = WCSession.default
    // A fresh launch asks for this before activation has finished; wait for it
    // rather than failing the one action the user just tapped.
    for _ in 0..<30 where session.activationState != .activated {
      try? await Task.sleep(for: .milliseconds(100))
    }
    guard session.activationState == .activated, session.isReachable else { return nil }
    return await withCheckedContinuation { continuation in
      let box = ConfigReply(continuation)
      session.sendMessage(["request": "watchConfig"], replyHandler: { reply in
        guard let data = reply["config"] as? Data,
              let config = try? JSONDecoder().decode(ServerConfig.self, from: data) else {
          box.finish(nil)
          return
        }
        box.finish(config)
      }, errorHandler: { _ in
        box.finish(nil)
      })
      DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
        box.finish(nil)
      }
    }
  }

  func sendAccent(_ hex: String) {
    guard let session, session.activationState == .activated else { return }
    let payload: [String: Any] = ["accent": hex]
    if session.isReachable {
      session.sendMessage(payload, replyHandler: nil)
    }
    session.transferUserInfo(payload)
  }

  func sendCadence(_ seconds: Int) {
    guard let session, session.activationState == .activated else { return }
    let payload: [String: Any] = ["cadence": seconds]
    if session.isReachable {
      session.sendMessage(payload, replyHandler: nil)
    }
    session.transferUserInfo(payload)
  }

  func send(_ config: ServerConfig) {
    pending = config
    guard let session, session.activationState == .activated else { return }
    guard session.isPaired, session.isWatchAppInstalled else { return }
    deliver(config)
  }

  private func deliver(_ config: ServerConfig) {
    guard WCSession.isSupported() else { return }
    let session = WCSession.default
    guard let data = try? JSONEncoder().encode(config) else { return }
    let context: [String: Any] = ["v": 1, "config": data, "sentAt": Date().timeIntervalSince1970]
    do {
      try session.updateApplicationContext(context)
      state.lastContextAt = Date()
      pending = nil
      refresh()
    } catch {
      // The watch app may not have launched yet; userInfo queues until it does.
      session.transferUserInfo(context)
      refresh()
    }
  }

  private func refresh() {
    guard WCSession.isSupported() else { state.supported = false; return }
    let session = WCSession.default
    state.supported = true
    state.paired = session.isPaired
    state.installed = session.isWatchAppInstalled
    state.reachable = session.isReachable
    state.activationError = session.activationState == .activated ? nil : "Waiting for WatchConnectivity"
    onChange?(state)
  }
}

extension WatchSync: WCSessionDelegate {
  nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
    let message = error?.localizedDescription
    Task { @MainActor in
      self.state.activationError = message
      self.refresh()
      self.flushIfPossible()
    }
  }

  nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
    Task { @MainActor in
      self.refresh()
      self.flushIfPossible()
    }
  }

  nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
    Task { @MainActor in
      self.refresh()
      self.flushIfPossible()
    }
  }

  nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

  nonisolated func sessionDidDeactivate(_ session: WCSession) {
    session.activate()
  }

  nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
    let wantsSnapshot = message["request"] as? String == "snapshot"
    let wantsConfig = message["request"] as? String == "config"
    let log = message["watchLog"] as? Data
    let reply = ReplyOnce(replyHandler)
    Task { @MainActor in
      if wantsConfig, let config = self.configured() {
        self.deliver(config)
      }
      if wantsSnapshot {
        if let data = await self.snapshotProvider?() {
          reply.call(["snapshot": data])
        } else {
          reply.call(["error": "unavailable"])
        }
      } else {
        reply.call(["ok": true])
      }
      if let log { self.receiveEvents(log) }
      self.refresh()
    }
  }

  nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    let pushToken = message["pushToken"] as? String
    let wantsConfig = message["request"] as? String == "config"
    let log = message["watchLog"] as? Data
    let accent = message["accent"] as? String
    Task { @MainActor in
      if wantsConfig, let config = self.configured() {
        self.deliver(config)
      }
      if let log { self.receiveEvents(log) }
      if let pushToken { self.onPushToken?(pushToken) }
      if let accent { self.onAccent?(accent) }
      self.refresh()
    }
  }

  nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    let data = userInfo["watchLog"] as? Data
    let pushToken = userInfo["pushToken"] as? String
    let accent = userInfo["accent"] as? String
    Task { @MainActor in
      if let data { self.receiveEvents(data) }
      if let pushToken { self.onPushToken?(pushToken) }
      if let accent { self.onAccent?(accent) }
    }
  }

  nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
    let data = applicationContext["watchLog"] as? Data
    let pushToken = applicationContext["pushToken"] as? String
    Task { @MainActor in
      if let data { self.receiveEvents(data) }
      if let pushToken { self.onPushToken?(pushToken) }
    }
  }

  @MainActor
  private func receiveEvents(_ data: Data) {
    guard let incoming = try? JSONDecoder().decode([WatchEvent].self, from: data) else { return }
    var merged = WatchEventLog.load()
    let known = Set(merged.map(\.id))
    merged = (incoming.filter { !known.contains($0.id) } + merged)
      .sorted { $0.date > $1.date }
    WatchEventLog.save(merged)
    onEvents?(Array(merged.prefix(50)))
  }

  @MainActor
  private func configured() -> ServerConfig? { pending ?? ServerStore.load() }

  /// Delivers the pending config once the watch can take it.
  @MainActor
  private func flushIfPossible() {
    guard WCSession.isSupported() else { return }
    let session = WCSession.default
    guard session.activationState == .activated,
          session.isPaired,
          session.isWatchAppInstalled,
          session.isReachable,
          let config = pending ?? configured() else { return }
    deliver(config)
  }
}


private final class ConfigReply: @unchecked Sendable {
  private let lock = NSLock()
  private var done = false
  private let continuation: CheckedContinuation<ServerConfig?, Never>

  init(_ continuation: CheckedContinuation<ServerConfig?, Never>) {
    self.continuation = continuation
  }

  func finish(_ value: ServerConfig?) {
    lock.lock()
    if done {
      lock.unlock()
      return
    }
    done = true
    lock.unlock()
    continuation.resume(returning: value)
  }
}

private final class ReplyOnce: @unchecked Sendable {
  private let lock = NSLock()
  private var done = false
  private let handler: ([String: Any]) -> Void

  init(_ handler: @escaping ([String: Any]) -> Void) {
    self.handler = handler
  }

  func call(_ reply: [String: Any]) {
    lock.lock()
    if done {
      lock.unlock()
      return
    }
    done = true
    lock.unlock()
    handler(reply)
  }
}
