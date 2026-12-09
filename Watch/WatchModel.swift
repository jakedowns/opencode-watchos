import Foundation
import Observation
import WatchKit
import WidgetKit

@MainActor
@Observable
final class WatchModel {
  enum Phase: Equatable {
    case idle
    case loading
    case ready
    case offline
  }

  private(set) var config: ServerConfig?
  private(set) var info: ServerInfo?
  private(set) var snapshots: [SessionSnapshot] = []
  var phase: Phase = .idle
  var lastUpdated: Date?
  var errorText: String?
  var isRefreshing = false
  var actionInFlight: String?
  var cadence: RefreshCadence = .current

  struct RefreshStat: Sendable, Equatable {
    var requests: Int
    var milliseconds: Int
    var date: Date
    var viaPhone: Bool = false
  }

  private(set) var lastRefreshStat: RefreshStat?

  struct Failure: Equatable {
    var id: String
    var message: String
  }

  private(set) var lastFailure: Failure?

  private var api: OpenCodeAPI?
  private var previews: [String: String] = [:]
  private var userPreviews: [String: String] = [:]
  private var previewStamps: [String: Double] = [:]
  private var previewLoadedAt: [String: Date] = [:]
  /// Child session → root session. A subagent's permission or question arrives
  /// under the child's ID; the Watch only lists roots, so requests have to be
  /// resolved up their family before they can be attached.
  private var rootCache: [String: String] = [:]

  private static let cacheKey = "watch.sessions.cache.v1"

  private struct CachedSessions: Codable {
    var server: String
    var savedAt: Date
    var snapshots: [SessionSnapshot]
  }

  init() {
    config = ServerStore.load()
    #if DEBUG
    let devURL = ProcessInfo.processInfo.environment["OC_DEV_URL"]
      ?? UserDefaults.standard.string(forKey: "OC_DEV_URL")
    let devToken = ProcessInfo.processInfo.environment["OC_DEV_TOKEN"]
      ?? UserDefaults.standard.string(forKey: "OC_DEV_TOKEN")
    if let url = devURL, let token = devToken {
      let seeded = ServerConfig(name: "Local", urls: [url], username: "opencode", token: token)
      if config?.urls.first != url || config?.token != token {
        ServerStore.save(seeded)
        config = seeded
      }
    }
    #endif
    restoreCache()
    // The newest existing entry is where the previous run stopped: the useful
    // fact when the app dies a second or two after launch.
    let previous = WatchEventLog.load().first
    WatchEventLog.trace(
      "launch",
      detail: "build \(AppBuild.display) · \(snapshots.count) cached · \(config == nil ? "unpaired" : "paired") · prev \(previous?.kind ?? "none")"
    )
  }

  var needsYou: [SessionSnapshot] { snapshots.filter(\.needsYou) }
  var working: [SessionSnapshot] { snapshots.filter { $0.state == .working }.prefix(4).map { $0 } }
  var recentAll: [SessionSnapshot] { snapshots.filter { !$0.needsYou && $0.state != .working } }
  var recent: [SessionSnapshot] { recentAll.prefix(6).map { $0 } }
  var serverName: String { config?.displayName ?? "OpenCode" }

  /// Active runs use the chosen cadence; an idle Watch backs off to at least a
  /// minute, and Low Power Mode to two, so the radio is not woken for nothing.
  var nextPollDelay: TimeInterval {
    if ProcessInfo.processInfo.isLowPowerModeEnabled { return 120 }
    let busy = snapshots.contains { $0.state == .working || $0.state == .needsYou }
    let active = TimeInterval(cadence.rawValue)
    return busy ? active : max(60, active * 2)
  }

  var accentHex: String { AccentStore.shared.hex }

  /// Picked on the Watch; the iPhone adopts it so both screens match.
  func setAccent(_ hex: String) {
    AccentStore.shared.set(hex)
    WatchConfigReceiver.shared.sendAccent(AccentStore.shared.hex)
  }

  func adoptAccent(_ hex: String) {
    AccentStore.shared.set(hex)
  }

  func setCadence(_ value: RefreshCadence) {
    cadence = value
    RefreshCadence.save(value)
  }

  func reloadCadence() {
    cadence = .current
  }

  /// Project folders from the sessions on screen, newest first.
  var recentDirectories: [String] {
    var seen: Set<String> = []
    return snapshots
      .compactMap { $0.session.location?.directory }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  func reload() {
    let previous = config
    config = ServerStore.load()
    if config == nil {
      phase = .idle
      snapshots = []
      info = nil
      api = nil
      previews = [:]
      userPreviews = [:]
      previewStamps = [:]
      rootCache = [:]
      lastUpdated = nil
      UserDefaults.standard.removeObject(forKey: Self.cacheKey)
    } else if config != previous {
      snapshots = []
      previews = [:]
      previewStamps = [:]
      rootCache = [:]
      lastUpdated = nil
      restoreCache()
    }
  }

  func saveManual(url: String, username: String, token: String) async -> String? {
    let config = ServerConfig(
      name: ServerInfoName(from: url),
      urls: [url],
      username: username.isEmpty ? "opencode" : username,
      token: token
    )
    guard let resolved = await OpenCodeAPI.connect(config) else {
      return "Couldn’t reach that server"
    }
    var saved = resolved.config
    if let host = resolved.info.hostname, !host.isEmpty {
      saved.name = host.replacingOccurrences(of: ".local", with: "")
    }
    persist(saved)
    info = resolved.info
    snapshots = []
    lastUpdated = nil
    await refresh(force: true)
    return nil
  }

  func disconnect() {
    ServerStore.clear()
    WidgetBridge.saveGlance(WatchGlance())
    WidgetCenter.shared.reloadAllTimelines()
    config = nil
    api = nil
    snapshots = []
    info = nil
    phase = .idle
    lastUpdated = nil
    previews = [:]
    userPreviews = [:]
    previewStamps = [:]
    rootCache = [:]
    UserDefaults.standard.removeObject(forKey: Self.cacheKey)
  }

  // MARK: Refresh

  func refresh(force: Bool = false) async {
    guard let config else { return }
    guard !isRefreshing || force else { return }
    #if DEBUG
    if Demo.isFixtures {
      snapshots = DemoFixtures.snapshots()
      phase = .ready
      lastUpdated = Date()
      errorText = nil
      return
    }
    #endif
    if phase == .idle { phase = .loading }
    isRefreshing = true
    errorText = nil
    defer { isRefreshing = false }

    // The phone, when it can answer, is the low-power path: the Watch radio
    // stays asleep and the phone does the server round trips. Direct cellular
    // remains the fallback the moment the phone is unreachable.
    if PhoneRelay.shared.isReachable {
      WatchEventLog.trace("relay ask")
      if let relayed = await PhoneRelay.shared.snapshot() {
        WatchEventLog.trace("relay reply", detail: "\(relayed.snapshots.count) sessions")
        self.api = OpenCodeAPI(config: config)
        apply(relayed, viaPhone: true)
        return
      }
      WatchEventLog.trace("relay miss")
    }

    do {
      let result = try await SnapshotService.load(
        config: config,
        previews: previews,
        userPreviews: userPreviews,
        previewStamps: previewStamps
      )
      if result.config.urls != config.urls {
        persist(result.config)
      }
      WatchEventLog.trace(
        "refresh direct",
        detail: "\(result.snapshot.snapshots.count) sessions · \(result.elapsedMilliseconds)ms"
      )
      self.api = OpenCodeAPI(config: result.config)
      info = result.info
      previews = result.previews
      userPreviews = result.userPreviews
      previewStamps = result.previewStamps
      apply(
        result.snapshot,
        stat: RefreshStat(
          requests: result.requests,
          milliseconds: result.elapsedMilliseconds,
          date: result.snapshot.savedAt
        )
      )
    } catch APIError.unauthorized {
      phase = .offline
      errorText = "Token rejected. Pair again on your iPhone."
      WatchEventLog.trace("refresh failed", detail: errorText)
    } catch let APIError.message(text) {
      // The server answered; the payload or route did not work. Calling that
      // "offline" sent us chasing the network for a decode bug.
      errorText = text
      phase = snapshots.isEmpty ? .offline : .ready
      WatchEventLog.trace("refresh failed", detail: text)
    } catch let APIError.badResponse(code) {
      errorText = "Server answered \(code)"
      phase = snapshots.isEmpty ? .offline : .ready
      WatchEventLog.trace("refresh failed", detail: errorText)
    } catch {
      phase = .offline
      errorText = (error as? LocalizedError)?.errorDescription ?? "Couldn’t reach the server"
      WatchEventLog.trace("refresh failed", detail: errorText)
    }
  }

  #if DEBUG
  /// Screenshot mode: a pending permission and question on the freshest
  /// sessions, so the request UI can be previewed without staging a real ask.
  private func injectDemoRequests() {
    guard !snapshots.isEmpty else { return }
    var first = snapshots[0]
    first.state = .needsYou
    first.permissions = [
      PermissionRequest(id: "per_demo", sessionID: first.id, action: "bash", resources: ["npm run build"], save: nil)
    ]
    snapshots[0] = first
    if snapshots.count >= 2 {
      var second = snapshots[1]
      second.state = .needsYou
      second.forms = [
        FormRequest(id: "frm_demo", sessionID: second.id, title: "Deploy to production?", fields: [
          FormField(key: "choice", type: "string", title: nil, description: nil, required: true, options: [
            FormOption(value: "yes", label: "Deploy it", description: "Ship the build now"),
            FormOption(value: "no", label: "Not yet", description: "Keep it local"),
          ])
        ])
      ]
      snapshots[1] = second
    }
  }
  #endif

  private struct Attention {
    var permissions: [PermissionRequest] = []
    var forms: [FormRequest] = []
    var directories: Set<String> = []
    var requests: Int = 0
    var rootFor: [String: String] = [:]

    func root(for sessionID: String) -> String {
      sessionID == "global" ? sessionID : (rootFor[sessionID] ?? sessionID)
    }

    func needs(id: String) -> Bool {
      permissions.contains { root(for: $0.sessionID) == id }
        || forms.contains { $0.sessionID == "global" || root(for: $0.sessionID) == id }
    }
  }

  /// Pending requests live behind `location[directory]`, which boots that
  /// directory's whole service graph. Only ask for directories on screen.
  private func loadAttention(api: OpenCodeAPI, sessions: [SessionSummary]) async -> Attention {
    var seen: Set<String> = []
    let directories = sessions.compactMap(\.location?.directory).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(4)

    var combined = await withTaskGroup(of: Attention.self, returning: Attention.self) { group in
      for directory in directories {
        group.addTask {
          async let permissions = (try? await api.permissions(directory: directory)) ?? []
          async let forms = (try? await api.forms(directory: directory)) ?? []
          return Attention(permissions: await permissions, forms: await forms, directories: [directory])
        }
      }
      var combined = Attention()
      for await part in group {
        combined.permissions += part.permissions
        combined.forms += part.forms
        combined.directories.formUnion(part.directories)
      }
      return combined
    }

    // A request raised by a subagent carries the child session's ID. Walk the
    // family up to the root that is actually on screen, preserving the original
    // ID so replies still target the child.
    let roots = Set(sessions.map(\.id))
    let pendingIDs = Set(combined.permissions.map(\.sessionID) + combined.forms.map(\.sessionID))
      .filter { $0 != "global" }
    combined.requests = combined.directories.count * 2 + pendingIDs.count
    for sessionID in pendingIDs {
      combined.rootFor[sessionID] = await resolveRoot(api: api, sessionID: sessionID, roots: roots)
    }
    return combined
  }

  private func resolveRoot(api: OpenCodeAPI, sessionID: String, roots: Set<String>) async -> String {
    if roots.contains(sessionID) { return sessionID }
    if let cached = rootCache[sessionID] { return cached }
    var current = sessionID
    var lineage: [String] = []
    var visited: Set<String> = []
    while visited.insert(current).inserted {
      if roots.contains(current) {
        for id in lineage { rootCache[id] = current }
        rootCache[current] = current
        return current
      }
      lineage.append(current)
      guard let session = try? await api.session(id: current) else { return sessionID }
      if let parent = session.parentID, !parent.isEmpty {
        current = parent
      } else {
        for id in lineage { rootCache[id] = current }
        rootCache[current] = current
        return current
      }
    }
    return sessionID
  }

  private static func preview(from messages: [TranscriptMessage]) -> String {
    for message in messages where message.type == "assistant" {
      let text = clean(message.plainText)
      if !text.isEmpty { return text }
      if let tool = message.toolLine { return tool }
    }
    return clean(messages.first?.plainText ?? "")
  }

  /// Markdown decoration and page blocks read as noise on a watch row.
  private static func clean(_ text: String) -> String {
    var text = text
    text = text.replacingOccurrences(of: #"<page>[\s\S]*?</page>"#, with: "", options: .regularExpression)
    let fence = String(repeating: Character(UnicodeScalar(96)!), count: 3)
    text = text.replacingOccurrences(of: fence + "[\\s\\S]*?" + fence, with: "code", options: .regularExpression)
    text = text.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
    text = text.replacingOccurrences(of: "[*_\u{60}>#]+", with: "", options: .regularExpression)
    text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func ordering(_ a: SessionSnapshot, _ b: SessionSnapshot) -> Bool {
    let rank: (SessionSnapshot) -> Int = {
      switch $0.state {
      case .needsYou: 0
      case .working: 1
      case .failed: 2
      case .interrupted: 3
      case .idle: 4
      }
    }
    if rank(a) != rank(b) { return rank(a) < rank(b) }
    return a.session.updatedAt > b.session.updatedAt
  }

  // MARK: Cache

  /// Stable identity for the saved snapshot, so a different server never shows
  /// another server's sessions while it connects.
  private static func cacheID(_ config: ServerConfig) -> String {
    config.urls.sorted().joined(separator: "|") + "|" + config.username
  }

  private func restoreCache() {
    guard let config,
          let data = UserDefaults.standard.data(forKey: Self.cacheKey),
          let cache = try? JSONDecoder().decode(CachedSessions.self, from: data),
          cache.server == Self.cacheID(config),
          !cache.snapshots.isEmpty else { return }
    snapshots = cache.snapshots
    lastUpdated = cache.savedAt
    phase = .loading
    previews = [:]
    userPreviews = [:]
    previewStamps = [:]
    for snapshot in snapshots {
      if let preview = snapshot.preview { previews[snapshot.id] = preview }
      if let userPreview = snapshot.userPreview { userPreviews[snapshot.id] = userPreview }
      previewStamps[snapshot.id] = snapshot.session.time?.updated ?? 0
    }
  }

  /// Persist what the wrist last saw. Previews are trimmed; the row only shows
  /// a couple of lines, and the cache should stay small.
  private func saveCache() {
    guard let config else { return }
    let trimmed = snapshots.prefix(18).map { snapshot -> SessionSnapshot in
      var copy = snapshot
      if let preview = copy.preview, preview.count > 600 {
        copy.preview = String(preview.prefix(600))
      }
      return copy
    }
    let cache = CachedSessions(server: Self.cacheID(config), savedAt: Date(), snapshots: Array(trimmed))
    guard let data = try? JSONEncoder().encode(cache) else { return }
    UserDefaults.standard.set(data, forKey: Self.cacheKey)
  }

  private func persist(_ config: ServerConfig) {
    ServerStore.save(config)
    self.config = config
  }

  /// Mirror the wrist glance into the widget container and ask WidgetKit to
  /// redraw the complication now rather than on its next timeline.
  private func publishGlance() {
    let waiting = snapshots.filter(\.needsYou)
    let top = waiting.first
    let glance = WatchGlance(
      needsYou: waiting.count,
      working: snapshots.filter { $0.state == .working }.count,
      topSessionID: top?.id,
      topTitle: top?.title,
      topRequest: top.flatMap { snapshot in
        snapshot.permissions.first?.summary ?? snapshot.forms.first?.title
      },
      updatedAt: Date()
    )
    WidgetBridge.saveGlance(glance)
    WidgetCenter.shared.reloadAllTimelines()
  }

  // MARK: Actions

  /// Tells the Mac the Watch is awake. Its own reply arrives moments later, so
  /// a fresh handshake is how the Mac knows an answer came from the wrist
  /// rather than the desktop. Opening the app also ends a desktop quiet window.
  /// Fire-and-forget: the action itself must not wait on this.
  func markSeen(opening: Bool, using api: OpenCodeAPI? = nil) {
    guard let api = api ?? self.api ?? config.map({ OpenCodeAPI(config: $0) }) else { return }
    Task(priority: .utility) {
      try? await api.watchPushSeen(opening: opening)
    }
  }

  /// Actions can be tapped from cached state before the first refresh finishes.
  /// That used to leave `api` nil, so the tap did nothing at all.
  private func client() async -> OpenCodeAPI? {
    if let api { return api }
    guard let config, let resolved = await OpenCodeAPI.connect(config) else { return nil }
    let made = OpenCodeAPI(config: resolved.config)
    api = made
    return made
  }

  func reply(to permission: PermissionRequest, decision: String) async {
    guard let api = await client() else {
      errorText = "Not connected yet. Pull down to refresh."
      return
    }
    markSeen(opening: false, using: api)
    actionInFlight = permission.id
    defer { actionInFlight = nil }
    do {
      try await api.reply(permission: permission, decision: decision)
      WKInterfaceDevice.current().play(.success)
      lastFailure = nil
      errorText = nil
      await refresh(force: true)
    } catch let APIError.conflict(message) {
      // A repeat of a tap that already landed is not a failure.
      WKInterfaceDevice.current().play(.success)
      errorText = nil
      lastFailure = nil
      dequeue(permission: permission.id)
      record("permission", "Already settled", detail: message)
      await refresh(force: true)
    } catch APIError.badResponse(404) {
      // The server does not know this request any more: answered elsewhere,
      // expired, or the session was replaced. Drop it and resync.
      WKInterfaceDevice.current().play(.success)
      errorText = nil
      lastFailure = nil
      dequeue(permission: permission.id)
      record("permission", "Dropped a request the server no longer has", detail: permission.summary)
      await refresh(force: true)
    } catch {
      WKInterfaceDevice.current().play(.failure)
      let message = (error as? LocalizedError)?.errorDescription ?? "Couldn’t send that answer"
      errorText = message
      lastFailure = Failure(id: permission.id, message: message)
      record("permission", message, detail: permission.summary)
    }
  }

  func answer(form: FormRequest, answers: [String: FormAnswer], directory: String) async {
    guard let api = await client() else {
      errorText = "Not connected yet. Pull down to refresh."
      return
    }
    markSeen(opening: false, using: api)
    actionInFlight = form.id
    defer { actionInFlight = nil }
    do {
      try await api.answer(form: form, answers: answers, directory: directory)
      WKInterfaceDevice.current().play(.success)
      lastFailure = nil
      errorText = nil
      await refresh(force: true)
    } catch let APIError.conflict(message) {
      WKInterfaceDevice.current().play(.success)
      errorText = nil
      lastFailure = nil
      dequeue(form: form.id)
      record("form", "Already settled", detail: message)
      await refresh(force: true)
    } catch APIError.badResponse(404) {
      WKInterfaceDevice.current().play(.success)
      errorText = nil
      lastFailure = nil
      dequeue(form: form.id)
      record("form", "Dropped a question the server no longer has", detail: form.title)
      await refresh(force: true)
    } catch {
      WKInterfaceDevice.current().play(.failure)
      let message = (error as? LocalizedError)?.errorDescription ?? "Couldn’t send that answer"
      errorText = message
      lastFailure = Failure(id: form.id, message: message)
      record("form", message, detail: form.title)
    }
  }

  private func apply(_ snapshot: WatchSnapshot, viaPhone: Bool = false, stat: RefreshStat? = nil) {
    let previouslyWaiting = Set(snapshots.filter(\.needsYou).map(\.id))
    snapshots = snapshot.snapshots
    for item in snapshot.snapshots {
      if let preview = item.preview { previews[item.id] = preview }
      if let userPreview = item.userPreview { userPreviews[item.id] = userPreview }
      previewStamps[item.id] = item.session.time?.updated ?? 0
    }
    errorText = nil
    saveCache()
    publishGlance()
    #if DEBUG
    if Demo.isOn { injectDemoRequests() }
    #endif
    let waiting = Set(snapshots.filter(\.needsYou).map(\.id))
    if !waiting.subtracting(previouslyWaiting).isEmpty, phase == .ready {
      WKInterfaceDevice.current().play(.notification)
    }
    phase = .ready
    lastUpdated = snapshot.savedAt
    if let stat {
      lastRefreshStat = stat
    } else if viaPhone {
      lastRefreshStat = RefreshStat(requests: 0, milliseconds: 0, date: snapshot.savedAt, viaPhone: true)
    }
  }

  /// A request the server no longer knows about must leave the wrist now, not
  /// when the next poll lands.
  private func dequeue(permission id: String) {
    for index in snapshots.indices {
      snapshots[index].permissions.removeAll { $0.id == id }
    }
  }

  private func dequeue(form id: String) {
    for index in snapshots.indices {
      snapshots[index].forms.removeAll { $0.id == id }
    }
  }

  private func record(_ kind: String, _ message: String, detail: String?) {
    WatchEventLog.append(WatchEvent(kind: kind, message: message, detail: detail))
    WatchConfigReceiver.shared.sendEvents(WatchEventLog.load())
  }

  /// The home list only carries previews for active or waiting sessions. An
  /// idle session's text is fetched when it is opened, not on every poll.
  func loadPreview(for sessionID: String) async {
    guard let api, phase == .ready else { return }
    if let last = previewLoadedAt[sessionID], Date().timeIntervalSince(last) < 10 { return }
    guard let messages = try? await api.messages(sessionID: sessionID, limit: 10) else { return }
    let preview = SnapshotService.preview(from: messages)
    let userPreview = SnapshotService.userPreview(from: messages)
    previewLoadedAt[sessionID] = Date()
    previews[sessionID] = preview
    if !userPreview.isEmpty { userPreviews[sessionID] = userPreview }
    // The reply path can refresh this array while the messages were loading;
    // never reuse an index captured before the await.
    guard let index = snapshots.firstIndex(where: { $0.id == sessionID }) else { return }
    var snapshot = snapshots[index]
    snapshot.preview = preview
    snapshot.userPreview = userPreview.isEmpty ? nil : userPreview
    snapshots[index] = snapshot
  }

  func createSession(directory: String, text: String) async -> SessionSnapshot? {
    guard let api = await client() else {
      errorText = "Not connected yet. Pull down to refresh."
      return nil
    }
    actionInFlight = "new-session"
    defer { actionInFlight = nil }
    do {
      let session = try await api.createSession(directory: directory, prompt: text)
      WKInterfaceDevice.current().play(.success)
      await refresh(force: true)
      return snapshots.first { $0.id == session.id }
        ?? SessionSnapshot(session: session, state: .working, preview: text)
    } catch {
      WKInterfaceDevice.current().play(.failure)
      let message = (error as? LocalizedError)?.errorDescription ?? "Couldn’t start that session"
      errorText = message
      record("new-session", message, detail: directory)
      return nil
    }
  }

  func defaultDirectory() async -> String? {
    if let first = recentDirectories.first { return first }
    if let api { return await api.defaultDirectory() }
    guard let config, let resolved = await OpenCodeAPI.connect(config) else { return nil }
    return await OpenCodeAPI(config: resolved.config).defaultDirectory()
  }

  func stop(_ session: SessionSummary) async {
    guard let api = await client() else { return }
    actionInFlight = session.id
    defer { actionInFlight = nil }
    do {
      try await api.interrupt(sessionID: session.id)
      WKInterfaceDevice.current().play(.click)
      await refresh(force: true)
    } catch {
      errorText = "Couldn’t stop that session"
    }
  }

  func send(_ text: String, attachment: OpenCodeAPI.PromptAttachment? = nil, to session: SessionSummary) async -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    // A sketch on its own is a complete message; the server takes an empty
    // text field when a file is attached.
    guard let api, !trimmed.isEmpty || attachment != nil else { return false }
    markSeen(opening: false, using: api)
    WatchEventLog.trace(attachment == nil ? "reply send" : "reply send image")
    actionInFlight = session.id
    defer { actionInFlight = nil }
    do {
      try await api.prompt(
        sessionID: session.id,
        text: trimmed,
        attachments: attachment.map { [$0] } ?? []
      )
      WatchEventLog.trace("reply ok")
      WKInterfaceDevice.current().play(.success)
      await refresh(force: true)
      return true
    } catch {
      WKInterfaceDevice.current().play(.failure)
      let message = (error as? LocalizedError)?.errorDescription ?? "Couldn’t send that message"
      errorText = message
      lastFailure = Failure(id: session.id, message: message)
      record("prompt", message, detail: session.title)
      return false
    }
  }
}

private func ServerInfoName(from url: String) -> String {
  URLComponents(string: url)?.host ?? "OpenCode"
}
