import Foundation
import Observation

@MainActor
@Observable
final class PhoneModel {
  enum Status: Equatable {
    case idle
    case checking
    case connected
    case failed(String)
  }

  private(set) var config: ServerConfig?
  private(set) var info: ServerInfo?
  var status: Status = .idle
  var watch: WatchState = .init()
  var pairing = false
  var pairingError: String?
  var sentToWatchAt: Date?
  var watchEvents: [WatchEvent] = []
  var pushToken: String? = UserDefaults.standard.string(forKey: "watch.push.token")
  var notificationsEnabled: Bool = UserDefaults.standard.object(forKey: "watch.push.enabled") as? Bool ?? true
  /// While the Mac is quiet after a desktop reply, the card says until when.
  var quietUntil: Date?
  var notificationsBusy = false
  var notificationsError: String?
  var testPushBusy = false
  var testPushSentAt: Date?
  var testPushError: String?
  var tokenSyncBusy = false
  var tokenSyncStatus: String?
  var tokenSyncError: String?
  var restoring = false
  var restoreError: String?
  var cadence: RefreshCadence = .current

  let sync = WatchSync()
  private var verifying = false
  private var relayCache: (WatchSnapshot, Date)?

  init() {
    config = ServerStore.load()
    watchEvents = WatchEventLog.load()
    cadence = .current
    #if DEBUG
    if watchEvents.isEmpty, ProcessInfo.processInfo.environment["OC_DEMO_LOG"] == "1" {
      watchEvents = [
        WatchEvent(
          kind: "form",
          message: "Expected string array for form field: q0",
          detail: "Upgrade billing API"
        )
      ]
    }
    #endif
    #if DEBUG
    if let url = ProcessInfo.processInfo.environment["OC_DEV_URL"],
       let token = ProcessInfo.processInfo.environment["OC_DEV_TOKEN"] {
      let seeded = ServerConfig(name: "Local", urls: [url], token: token)
      if config?.urls.first != url || config?.token != token {
        ServerStore.save(seeded)
        config = seeded
      }
    }
    #endif
    sync.onEvents = { [weak self] events in
      self?.watchEvents = events
    }
    sync.onPushToken = { [weak self] token in
      self?.pushToken = token
      UserDefaults.standard.set(token, forKey: "watch.push.token")
    }
    sync.onAccent = { hex in
      // Picked on the Watch; adopt it here so both screens match.
      AccentStore.shared.set(hex)
    }
    sync.snapshotProvider = { [weak self] in
      await self?.relaySnapshotData()
    }
    sync.onChange = { [weak self] state in
      // Only project the connection state here. Sending from this callback
      // recursed: send -> deliver -> refresh -> onChange -> send -> …
      self?.watch = state
      if let sentAt = state.lastContextAt {
        self?.sentToWatchAt = sentAt
      }
    }
    sync.activate()
    if config != nil {
      Task { await verify() }
      Task { await loadNotificationsState() }
    }
  }

  var isConfigured: Bool { config != nil }

  func verify() async {
    guard let config, !verifying else { return }
    verifying = true
    defer { verifying = false }
    status = .checking
    if let resolved = await OpenCodeAPI.connect(config) {
      self.config = resolved.config
      info = resolved.info
      status = .connected
      ServerStore.save(resolved.config)
      sync.send(resolved.config)
      sentToWatchAt = Date()
    } else {
      status = .failed("Couldn’t reach \(config.displayAddress)")
    }
  }

  func pair(_ target: PairingTarget) async {
    pairing = true
    pairingError = nil
    defer { pairing = false }

    guard let (config, info) = await PairingLink.redeem(target) else {
      pairingError = "That pairing code didn’t work. Run \(opencodePairCommand) again and scan the new code."
      return
    }
    adopt(config, info: info)
  }

  func saveManual(url: String, username: String, token: String) async -> String? {
    let config = ServerConfig(
      name: URLComponents(string: url)?.host ?? "OpenCode",
      urls: [url],
      username: username.isEmpty ? "opencode" : username,
      token: token
    )
    guard let resolved = await OpenCodeAPI.connect(config) else {
      return "Couldn’t reach that server. Check the address and token."
    }
    adopt(resolved.config, info: resolved.info)
    return nil
  }

  private func adopt(_ config: ServerConfig, info: ServerInfo?) {
    var config = config
    // The name in the pairing link (the person's label) wins over the Mac's
    // own hostname; fall back to the hostname when the link didn't carry one.
    if config.name.isEmpty || config.name == "OpenCode",
       let host = info?.hostname, !host.isEmpty {
      config.name = host.replacingOccurrences(of: ".local", with: "")
    }
    self.config = config
    self.info = info
    status = .connected
    ServerStore.save(config)
    sync.send(config)
    sentToWatchAt = Date()
  }

  /// Recovery when this phone has no config but the Watch still does: pull the
  /// Watch's copy, adopt it, then verify and merge the addresses it advertises.
  func restoreFromWatch() async {
    guard !restoring, config == nil else { return }
    restoring = true
    restoreError = nil
    defer { restoring = false }
    guard let restored = await sync.requestConfig() else {
      restoreError = sync.state.reachable
        ? "The Watch didn’t hand over its setup. Try again."
        : "Bring the Watch close and open OpenWatch on it, then try again."
      return
    }
    adopt(restored, info: nil)
    await verify()
  }

  func unpair() {
    ServerStore.clear()
    config = nil
    info = nil
    status = .idle
    sentToWatchAt = nil
  }

  /// The Watch asks for this over WatchConnectivity. A short cache keeps a
  /// 15s Watch cadence from turning into a full server read every time.
  private func relaySnapshotData() async -> Data? {
    guard let config else { return nil }
    if let (cached, at) = relayCache, Date().timeIntervalSince(at) < 8 {
      return try? JSONEncoder().encode(cached)
    }
    guard let result = try? await SnapshotService.load(config: config) else { return nil }
    relayCache = (result.snapshot, Date())
    return try? JSONEncoder().encode(result.snapshot)
  }

  func setNotifications(_ enabled: Bool) {
    guard !notificationsBusy else { return }
    let previous = notificationsEnabled
    notificationsEnabled = enabled
    notificationsError = nil
    notificationsBusy = true
    Task {
      do {
        guard let config else { throw APIError.noAddress }
        let actual = try await OpenCodeAPI(config: config).setWatchPush(enabled: enabled)
        notificationsEnabled = actual
        UserDefaults.standard.set(actual, forKey: "watch.push.enabled")
      } catch {
        notificationsEnabled = previous
        notificationsError = "Couldn’t update notifications"
      }
      notificationsBusy = false
    }
  }

  func sendTestPush() {
    guard !testPushBusy else { return }
    testPushBusy = true
    testPushSentAt = nil
    testPushError = nil
    Task {
      do {
        guard let config else { throw APIError.noAddress }
        try await OpenCodeAPI(config: config).sendTestPush()
        testPushSentAt = Date()
      } catch {
        testPushError = error.localizedDescription
      }
      testPushBusy = false
    }
  }

  /// Hands the token the Watch just sent us to the Mac. Without this the Mac
  /// keeps pushing to the previous install's token and APNs answers 410.
  func updateMacToken() {
    guard !tokenSyncBusy, let token = pushToken, !token.isEmpty else { return }
    tokenSyncBusy = true
    tokenSyncStatus = nil
    tokenSyncError = nil
    Task {
      do {
        guard let config else { throw APIError.noAddress }
        try await OpenCodeAPI(config: config).setWatchPushToken(token)
        tokenSyncStatus = "The Mac is using this Watch’s token"
      } catch {
        tokenSyncError = error.localizedDescription
      }
      tokenSyncBusy = false
    }
  }

  func clearMacToken() {
    guard !tokenSyncBusy else { return }
    tokenSyncBusy = true
    tokenSyncStatus = nil
    tokenSyncError = nil
    Task {
      do {
        guard let config else { throw APIError.noAddress }
        try await OpenCodeAPI(config: config).clearWatchPushToken()
        tokenSyncStatus = "Removed the token from the Mac"
      } catch {
        tokenSyncError = error.localizedDescription
      }
      tokenSyncBusy = false
    }
  }

  private func loadNotificationsState() async {
    guard let config else { return }
    if let status = try? await OpenCodeAPI(config: config).watchPushStatus() {
      notificationsEnabled = status.enabled
      quietUntil = status.quietUntil
      UserDefaults.standard.set(status.enabled, forKey: "watch.push.enabled")
    }
  }

  var accentHex: String { AccentStore.shared.hex }

  func setAccent(_ hex: String) {
    AccentStore.shared.set(hex)
    sync.sendAccent(AccentStore.shared.hex)
  }

  func resetAccent() {
    AccentStore.shared.reset()
    sync.sendAccent(AccentStore.shared.hex)
  }

  func setCadence(_ value: RefreshCadence) {
    cadence = value
    RefreshCadence.save(value)
    sync.sendCadence(value.rawValue)
  }

  func clearWatchLog() {
    WatchEventLog.clear()
    watchEvents = []
  }

  func resendToWatch() {
    guard let config else { return }
    sync.send(config)
    sentToWatchAt = Date()
  }

  var opencodePairCommand: String { "opencode pair" }
}
