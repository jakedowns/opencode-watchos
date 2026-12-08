import Foundation

/// The compact state the phone hands to the Watch over WatchConnectivity.
struct WatchSnapshot: Codable, Sendable {
  var snapshots: [SessionSnapshot]
  var savedAt: Date
}

struct SnapshotResult: Sendable {
  var config: ServerConfig
  var info: ServerInfo
  var snapshot: WatchSnapshot
  var previews: [String: String]
  var userPreviews: [String: String]
  var previewStamps: [String: Double]
  var requests: Int
  var elapsedMilliseconds: Int
}

/// Shared by the Watch (direct, cellular-capable path) and the iPhone relay.
/// Both build the same snapshot so the UI cannot diverge.
enum SnapshotService {
  static func load(
    config: ServerConfig,
    previews previousPreviews: [String: String] = [:],
    userPreviews previousUserPreviews: [String: String] = [:],
    previewStamps previousStamps: [String: Double] = [:],
    previewLimit: Int = 3,
    sessionLimit: Int = 24
  ) async throws -> SnapshotResult {
    let started = Date()
    guard let resolved = await OpenCodeAPI.connect(config) else { throw APIError.unreachable }
    let api = OpenCodeAPI(config: resolved.config)

    async let sessionsTask = api.sessions(limit: sessionLimit)
    async let activeTask = api.active()
    let sessions = try await sessionsTask
    let active = (try? await activeTask) ?? []
    var requests = 2

    let attention = await loadAttention(api: api, sessions: sessions)
    requests += attention.requests

    var previews = previousPreviews
    var userPreviews = previousUserPreviews
    var stamps = previousStamps
    let candidates = sessions
      .filter { active.contains($0.id) || attention.needs(id: $0.id) }
      .prefix(previewLimit)
    for session in candidates {
      let stamp = session.time?.updated ?? 0
      if stamps[session.id] == stamp, let cached = previews[session.id], !cached.isEmpty { continue }
      guard let messages = try? await api.messages(sessionID: session.id, limit: 10) else { continue }
      requests += 1
      previews[session.id] = preview(from: messages)
      // A long tool-heavy run can fill the window with no user message; keep
      // the prompt we already know rather than blanking the card.
      let prompt = userPreview(from: messages)
      if !prompt.isEmpty { userPreviews[session.id] = prompt }
      stamps[session.id] = stamp
    }

    let snapshots = sessions.map { session in
      let permissions = attention.permissions.filter { permission in
        attention.root(for: permission.sessionID) == session.id
      }
      let forms = attention.forms.filter { form in
        form.sessionID == "global" || attention.root(for: form.sessionID) == session.id
      }
      let state: RunState
      if !permissions.isEmpty || !forms.isEmpty {
        state = .needsYou
      } else if active.contains(session.id) || session.isRunning {
        state = .working
      } else if session.outcome == "failed" {
        state = .failed
      } else if session.outcome == "interrupted" {
        state = .interrupted
      } else {
        state = .idle
      }
      return SessionSnapshot(
        session: session,
        state: state,
        preview: previews[session.id],
        userPreview: userPreviews[session.id]?.isEmpty == false ? userPreviews[session.id] : nil,
        permissions: permissions,
        forms: forms
      )
    }
    .filter { $0.state != .idle || $0.session.updatedAt > Date().addingTimeInterval(-60 * 60 * 24 * 21) }
    .prefix(18)
    .map { $0 }
    .sorted(by: ordering)

    let now = Date()
    return SnapshotResult(
      config: resolved.config,
      info: resolved.info,
      snapshot: WatchSnapshot(snapshots: Array(snapshots), savedAt: now),
      previews: previews,
      userPreviews: userPreviews,
      previewStamps: stamps,
      requests: requests,
      elapsedMilliseconds: Int(now.timeIntervalSince(started) * 1000)
    )
  }

  // MARK: Requests

  struct Attention {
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

  private static func loadAttention(api: OpenCodeAPI, sessions: [SessionSummary]) async -> Attention {
    var seen: Set<String> = []
    let directories = sessions
      .compactMap { $0.location?.directory }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
      .prefix(4)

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

    let roots = Set(sessions.map(\.id))
    let pendingIDs = Set(combined.permissions.map(\.sessionID) + combined.forms.map(\.sessionID))
      .filter { $0 != "global" }
    combined.requests = combined.directories.count * 2 + pendingIDs.count
    var rootCache: [String: String] = [:]
    for sessionID in pendingIDs {
      if let cached = rootCache[sessionID] {
        combined.rootFor[sessionID] = cached
        continue
      }
      let (root, mapping) = await resolveRoot(api: api, sessionID: sessionID, roots: roots)
      rootCache.merge(mapping) { _, new in new }
      combined.rootFor[sessionID] = root
    }
    return combined
  }

  private static func resolveRoot(
    api: OpenCodeAPI, sessionID: String, roots: Set<String>
  ) async -> (String, [String: String]) {
    if roots.contains(sessionID) { return (sessionID, [sessionID: sessionID]) }
    var current = sessionID
    var lineage: [String] = []
    var visited: Set<String> = []
    while visited.insert(current).inserted {
      if roots.contains(current) {
        var mapping: [String: String] = [:]
        for id in lineage { mapping[id] = current }
        mapping[current] = current
        return (current, mapping)
      }
      lineage.append(current)
      guard let session = try? await api.session(id: current) else { return (sessionID, [:]) }
      if let parent = session.parentID, !parent.isEmpty {
        current = parent
      } else {
        var mapping: [String: String] = [:]
        for id in lineage { mapping[id] = current }
        mapping[current] = current
        return (current, mapping)
      }
    }
    return (sessionID, [:])
  }

  // MARK: Previews

  static func preview(from messages: [TranscriptMessage]) -> String {
    for message in messages where message.type == "assistant" {
      let text = clean(message.plainText)
      if !text.isEmpty { return text }
      if let tool = message.toolLine { return tool }
    }
    return clean(messages.first?.plainText ?? "")
  }

  /// Markdown decoration and page blocks read as noise on a watch row.
  static func userPreview(from messages: [TranscriptMessage]) -> String {
    for message in messages where message.type == "user" {
      let text = clean(message.plainText)
      if !text.isEmpty { return text }
    }
    return ""
  }

  static func clean(_ text: String) -> String {
    var text = text
    text = text.replacingOccurrences(of: #"<page>[\s\S]*?</page>"#, with: "", options: .regularExpression)
    let fence = String(repeating: Character(UnicodeScalar(96)!), count: 3)
    text = text.replacingOccurrences(of: fence + "[\\s\\S]*?" + fence, with: "code", options: .regularExpression)
    text = text.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
    text = text.replacingOccurrences(of: "[*_\u{60}>#]+", with: "", options: .regularExpression)
    text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  // MARK: Ordering

  static func ordering(_ a: SessionSnapshot, _ b: SessionSnapshot) -> Bool {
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
}
