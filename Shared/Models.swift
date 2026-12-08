import Foundation

/// A paired OpenCode server. `urls` are ordered candidates: the address that
/// paired first, then the LAN/tailnet/remote addresses the server reported.
struct ServerConfig: Codable, Equatable, Sendable {
  var name: String
  var urls: [String]
  var username: String
  var token: String

  init(name: String, urls: [String], username: String = "opencode", token: String) {
    self.name = name
    self.urls = urls
    self.username = username
    self.token = token
  }

  var displayName: String { name.isEmpty ? "OpenCode" : name }

  /// Host and port, e.g. "jacobs-air:4096".
  var displayAddress: String {
    guard let raw = urls.first, let url = URLComponents(string: raw) else { return urls.first ?? "" }
    return [url.host, url.port.map(String.init)].compactMap { $0 }.joined(separator: ":")
  }

  func normalized() -> ServerConfig {
    var copy = self
    var seen: Set<String> = []
    copy.urls = urls
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
      // A rotating tunnel URL would otherwise grow this forever; the address
      // that just worked is always first.
      .prefix(8)
      .map { $0 }
    copy.username = username.isEmpty ? "opencode" : username
    return copy
  }
}

// MARK: - Wire models

struct ServerInfo: Decodable, Sendable {
  var version: String?
  var hostname: String?
  var urls: [String]?
}

private struct InfoEnvelope: Decodable { var data: ServerInfo? }

struct SessionSummary: Codable, Identifiable, Sendable, Hashable {
  struct Time: Codable, Sendable, Hashable {
    var created: Double?
    var updated: Double?
    var busy: Double?
    var idle: Double?
  }

  struct Location: Codable, Sendable, Hashable {
    var directory: String?
  }

  struct Model: Codable, Sendable, Hashable {
    var id: String?
    var providerID: String?
  }

  var id: String
  var title: String
  var parentID: String?
  var time: Time?
  var outcome: String?
  var location: Location?
  var model: Model?
  var agent: String?

  var directory: String { location?.directory ?? "" }
  var updatedAt: Date { Date(timeIntervalSince1970: (time?.updated ?? time?.created ?? 0) / 1000) }

  /// A turn is in flight when the last busy stamp is newer than the last idle
  /// one and nothing settled it. /api/session/active is the fast path, but a
  /// server can omit a run that has only just started.
  var isRunning: Bool {
    guard outcome == nil, let busy = time?.busy else { return false }
    return busy > (time?.idle ?? 0)
  }
  var createdAt: Date { Date(timeIntervalSince1970: (time?.created ?? 0) / 1000) }

  /// The last time the run changed state, in seconds.
  var lastActivity: Date {
    let stamp = max(time?.busy ?? 0, max(time?.idle ?? 0, time?.updated ?? 0))
    return Date(timeIntervalSince1970: stamp / 1000)
  }
}

extension SessionSummary {
  /// A session created with POST /api/session carries no title until its first
  /// prompt lands. Decoding the list used to throw on that one row, which took
  /// the whole Watch offline while replies kept working.
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
    parentID = try container.decodeIfPresent(String.self, forKey: .parentID)
    time = try container.decodeIfPresent(Time.self, forKey: .time)
    outcome = try container.decodeIfPresent(String.self, forKey: .outcome)
    location = try container.decodeIfPresent(Location.self, forKey: .location)
    model = try container.decodeIfPresent(Model.self, forKey: .model)
    agent = try container.decodeIfPresent(String.self, forKey: .agent)
  }
}

struct SessionPage: Decodable, Sendable {
  var data: [SessionSummary]
}

struct ActivePayload: Decodable, Sendable {
  struct Activity: Decodable, Sendable {}
  var data: [String: Activity]
}

struct TranscriptMessage: Decodable, Sendable, Identifiable {
  struct Block: Decodable, Sendable {
    struct ToolState: Decodable, Sendable {
      var status: String?
    }
    var type: String
    var text: String?
    var name: String?
    var state: ToolState?
  }

  struct Time: Decodable, Sendable {
    var created: Double?
    var completed: Double?
  }

  var id: String
  var type: String
  var content: [Block]?
  /// A user message's prompt is a plain string on the message itself, not a
  /// content block. Without this the Watch had no "YOU" text at all.
  var text: String?
  var time: Time?

  /// The prose an assistant wrote, ignoring reasoning and tool churn.
  var plainText: String {
    let blocks = (content ?? [])
      .filter { $0.type == "text" }
      .compactMap(\.text)
      .joined(separator: "\n\n")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if !blocks.isEmpty { return blocks }
    return (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Last thing the run did when it wrote no prose: "Running execute", "Ran read".
  var toolLine: String? {
    guard let tool = (content ?? []).last(where: { $0.type == "tool" }), let name = tool.name else { return nil }
    switch tool.state?.status {
    case "running": return "Running \(name)"
    case "completed", "success": return "Ran \(name)"
    case "failed", "error": return "Failed \(name)"
    default: return name
    }
  }
}

struct MessagePage: Decodable, Sendable {
  var data: [TranscriptMessage]
}

struct PermissionRequest: Codable, Sendable, Identifiable, Equatable {
  var id: String
  var sessionID: String
  var action: String
  var resources: [String]?
  var save: [String]?

  var summary: String {
    let target = (resources ?? []).first { !$0.isEmpty && $0 != "*" }
    return target.map { "\(action) \($0)" } ?? action
  }
}

struct FormOption: Codable, Sendable, Identifiable, Equatable {
  var value: String
  var label: String
  var description: String?
  var id: String { value }
}

struct FormField: Codable, Sendable, Identifiable, Equatable {
  var key: String
  var type: String
  var title: String?
  var description: String?
  var required: Bool?
  var options: [FormOption]?
  var id: String { key }

  var choiceOptions: [FormOption]? {
    guard let options, type == "string" || type == "multiselect" else { return nil }
    return options
  }
}

struct FormRequest: Codable, Sendable, Identifiable, Equatable {
  var id: String
  var sessionID: String
  var title: String
  var fields: [FormField]?

  var isGlobal: Bool { sessionID == "global" }
  var firstField: FormField? { fields?.first }
}

struct PermissionPage: Decodable, Sendable {
  var data: [PermissionRequest]
}

struct FormPage: Decodable, Sendable {
  var data: [FormRequest]
}

enum FormAnswer: Sendable, Equatable {
  case string(String)
  case boolean(Bool)
  case strings([String])
}

struct MessageReceipt: Decodable, Sendable {
  var id: String?
}

// MARK: - Derived UI state

enum RunState: String, Codable, Equatable, Sendable {
  case needsYou
  case working
  case idle
  case interrupted
  case failed

  var label: String {
    switch self {
    case .needsYou: "Needs you"
    case .working: "Working"
    case .idle: "Idle"
    case .interrupted: "Interrupted"
    case .failed: "Failed"
    }
  }
}

struct SessionSnapshot: Codable, Identifiable, Sendable, Hashable {
  var session: SessionSummary
  var state: RunState
  var preview: String?
  var userPreview: String? = nil
  var permissions: [PermissionRequest] = []
  var forms: [FormRequest] = []

  var id: String { session.id }

  static func == (lhs: SessionSnapshot, rhs: SessionSnapshot) -> Bool { lhs.session == rhs.session && lhs.state == rhs.state }
  func hash(into hasher: inout Hasher) { hasher.combine(session.id) }

  var title: String { session.title.isEmpty ? "Untitled session" : session.title }
  var needsYou: Bool { state == .needsYou }
}
