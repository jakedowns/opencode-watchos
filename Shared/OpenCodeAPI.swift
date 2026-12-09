import Foundation

enum APIError: LocalizedError, Sendable {
  case noAddress
  case unauthorized
  case unreachable
  case badResponse(Int)
  case message(String)
  case conflict(String)

  var errorDescription: String? {
    switch self {
    case .noAddress: "No server address"
    case .unauthorized: "Server rejected the token"
    case .unreachable: "Couldn’t reach the server"
    case let .badResponse(code): "Server answered \(code)"
    case let .message(text): text
    case let .conflict(text): text
    }
  }
}

/// A thin V2 OpenCode client: enough of the REST surface for a watch.
struct OpenCodeAPI: Sendable {
  var config: ServerConfig
  private let urlSession: URLSession

  init(config: ServerConfig, urlSession: URLSession = .shared) {
    self.config = config.normalized()
    self.urlSession = urlSession
  }

  // MARK: Transport

  private func authorization() -> String {
    let raw = "\(config.username):\(config.token)"
    return "Basic " + Data(raw.utf8).base64EncodedString()
  }

  private func request(_ url: URL, method: String = "GET", body: Data? = nil, timeout: TimeInterval = 20) -> URLRequest {
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.timeoutInterval = timeout
    request.setValue(authorization(), forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if let body {
      request.httpBody = body
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    return request
  }

  private func url(path: String, query: [URLQueryItem] = []) throws -> URL {
    guard let base = config.urls.first, var components = URLComponents(string: base) else {
      throw APIError.noAddress
    }
    components.path = (components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path) + path
    if !query.isEmpty { components.queryItems = query }
    guard let url = components.url else { throw APIError.noAddress }
    return url
  }

  private func decoded<T: Decodable>(_ path: String, query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil, timeout: TimeInterval = 20) async throws -> T {
    let endpoint = try url(path: path, query: query)
    let (data, _) = try await send(request(endpoint, method: method, body: body, timeout: timeout))
    do {
      return try JSONDecoder().decode(T.self, from: data)
    } catch {
      throw APIError.message("Couldn’t read the server’s answer")
    }
  }

  private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    do {
      let (data, response) = try await urlSession.data(for: request)
      guard let http = response as? HTTPURLResponse else { throw APIError.unreachable }
      switch http.statusCode {
      case 200..<300: return (data, http)
      case 401, 403: throw APIError.unauthorized
      case 404: throw APIError.badResponse(404)
      case 409:
        struct ServerError: Decodable { var message: String? }
        let message = (try? JSONDecoder().decode(ServerError.self, from: data))?.message
        throw APIError.conflict(message?.isEmpty == false ? message! : "Already answered")
      case 400..<500:
        struct ServerError: Decodable { var message: String? }
        if let server = try? JSONDecoder().decode(ServerError.self, from: data),
           let message = server.message, !message.isEmpty {
          throw APIError.message(message)
        }
        throw APIError.badResponse(http.statusCode)
      default: throw APIError.badResponse(http.statusCode)
      }
    } catch let error as APIError {
      throw error
    } catch {
      throw APIError.unreachable
    }
  }

  private static func emptyBody(_ object: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: object)
  }

  // MARK: Reads

  func info() async throws -> ServerInfo {
    let (data, _) = try await send(request(try url(path: "/api/info"), timeout: 8))
    struct Direct: Decodable { var version: String?; var hostname: String?; var urls: [String]? }
    guard let info = try? JSONDecoder().decode(Direct.self, from: data) else {
      throw APIError.message("That address isn’t an OpenCode server")
    }
    return ServerInfo(version: info.version, hostname: info.hostname, urls: info.urls)
  }

  func sessions(limit: Int = 24) async throws -> [SessionSummary] {
    let page: SessionPage = try await decoded("/api/session", query: [
      URLQueryItem(name: "limit", value: String(limit)),
      URLQueryItem(name: "parentID", value: "null"),
      URLQueryItem(name: "archived", value: "false"),
      URLQueryItem(name: "order", value: "desc"),
    ])
    return page.data.filter { $0.parentID == nil }
  }

  func session(id: String) async throws -> SessionSummary {
    let envelope: DataEnvelope<SessionSummary> = try await decoded("/api/session/\(id)")
    return envelope.data
  }

  func active() async throws -> Set<String> {
    let payload: ActivePayload = try await decoded("/api/session/active", query: [])
    return Set(payload.data.keys)
  }

  func messages(sessionID: String, limit: Int = 8) async throws -> [TranscriptMessage] {
    let page: MessagePage = try await decoded("/api/session/\(sessionID)/message", query: [
      URLQueryItem(name: "order", value: "desc"),
      URLQueryItem(name: "limit", value: String(limit)),
    ])
    return page.data
  }

  func permissions(directory: String) async throws -> [PermissionRequest] {
    let page: PermissionPage = try await decoded("/api/permission/request", query: [
      URLQueryItem(name: "location[directory]", value: directory),
    ], timeout: 45)
    return page.data
  }

  func forms(directory: String) async throws -> [FormRequest] {
    let page: FormPage = try await decoded("/api/form", query: [
      URLQueryItem(name: "location[directory]", value: directory),
    ], timeout: 45)
    return page.data
  }

  // MARK: Writes

  func reply(permission: PermissionRequest, decision: String) async throws {
    let body = try Self.emptyBody(["decision": decision])
    _ = try await send(request(try url(path: "/api/session/\(permission.sessionID)/permission/\(permission.id)/reply"), method: "POST", body: body))
  }

  func answer(form: FormRequest, answers: [String: FormAnswer], directory: String) async throws {
    let encoded: [String: Any] = answers.mapValues { answer in
      switch answer {
      case let .string(value): value
      case let .boolean(value): value
      case let .strings(values): values
      }
    }
    let body = try Self.emptyBody(["answer": encoded])
    let query = form.isGlobal ? [URLQueryItem(name: "location[directory]", value: directory)] : []
    _ = try await send(request(try url(path: "/api/session/\(form.sessionID)/form/\(form.id)/reply", query: query), method: "POST", body: body))
  }

  func interrupt(sessionID: String) async throws {
    _ = try await send(request(try url(path: "/api/session/\(sessionID)/interrupt", query: [URLQueryItem(name: "resume", value: "true")]), method: "POST"))
  }

  /// A new root session in `directory`, then its first prompt.
  func createSession(directory: String, prompt text: String) async throws -> SessionSummary {
    // The create response is not a full session: it carries no title (and no
    // model or agent), so decoding it as SessionSummary used to fail after the
    // session had already been made. Read the id, prompt it, and describe it.
    struct Created: Decodable { var id: String }
    let id = "ses_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    let body = try Self.emptyBody(["id": id, "location": ["directory": directory]])
    let envelope: DataEnvelope<Created> = try await decoded(
      "/api/session", method: "POST", body: body, timeout: 30
    )
    try await prompt(sessionID: envelope.data.id, text: text)
    return SessionSummary(
      id: envelope.data.id,
      title: text.count > 80 ? String(text.prefix(80)) + "…" : text,
      parentID: nil,
      time: nil,
      outcome: nil,
      location: SessionSummary.Location(directory: directory),
      model: nil,
      agent: nil
    )
  }

  // MARK: Push switch

  func watchPushStatus() async throws -> WatchPushStatus {
    struct Reply: Decodable {
      struct Output: Decodable { var enabled: Bool; var quietUntil: Double? }
      var output: Output
    }
    struct Empty: Encodable {}
    struct Body: Encodable { var input: Empty }
    let body = try JSONEncoder().encode(Body(input: Empty()))
    let reply: Reply = try await decoded("/api/rpc/watch-push/getStatus", method: "POST", body: body, timeout: 10)
    return WatchPushStatus(
      enabled: reply.output.enabled,
      quietUntil: reply.output.quietUntil.map { Date(timeIntervalSince1970: $0 / 1000) }
    )
  }

  /// Tells the Mac the Watch is awake, so a reply that follows can be
  /// attributed to the wrist. `opening` also ends the quiet window that a
  /// reply on the desktop started.
  func watchPushSeen(opening: Bool) async throws {
    struct Input: Encodable { var opening: Bool }
    struct Body: Encodable { var input: Input }
    struct Reply: Decodable {
      struct Output: Decodable { var at: Double; var quietUntil: Double? }
      var output: Output
    }
    let body = try JSONEncoder().encode(Body(input: Input(opening: opening)))
    let _: Reply = try await decoded("/api/rpc/watch-push/seen", method: "POST", body: body, timeout: 10)
  }

  func setWatchPush(enabled: Bool) async throws -> Bool {
    struct Input: Encodable { var enabled: Bool }
    struct Body: Encodable { var input: Input }
    struct Reply: Decodable {
      struct Output: Decodable { var enabled: Bool }
      var output: Output
    }
    let body = try JSONEncoder().encode(Body(input: Input(enabled: enabled)))
    let reply: Reply = try await decoded("/api/rpc/watch-push/setEnabled", method: "POST", body: body, timeout: 10)
    return reply.output.enabled
  }

  /// Asks the Mac to send a real APNs alert to the paired Watch.
  func sendTestPush() async throws {
    struct Empty: Encodable {}
    struct Body: Encodable { var input: Empty }
    struct Reply: Decodable {
      struct Output: Decodable { var sent: Bool }
      var output: Output
    }
    let body = try JSONEncoder().encode(Body(input: Empty()))
    // The Mac waits up to 10s on APNs, so allow the round trip to finish.
    let reply: Reply = try await decoded("/api/rpc/watch-push/test", method: "POST", body: body, timeout: 15)
    guard reply.output.sent else {
      throw APIError.message("The Mac didn’t send the notification")
    }
  }

  /// Hands the Watch's current APNs token to the Mac. This is the fix for a
  /// reinstalled Watch app: the Mac's copy goes stale and APNs says 410.
  func setWatchPushToken(_ token: String) async throws {
    struct Input: Encodable { var token: String }
    struct Body: Encodable { var input: Input }
    struct Reply: Decodable {
      struct Output: Decodable { var saved: Bool }
      var output: Output
    }
    let body = try JSONEncoder().encode(Body(input: Input(token: token)))
    let reply: Reply = try await decoded("/api/rpc/watch-push/setToken", method: "POST", body: body, timeout: 10)
    guard reply.output.saved else {
      throw APIError.message("The Mac didn’t save the token")
    }
  }

  func clearWatchPushToken() async throws {
    struct Empty: Encodable {}
    struct Body: Encodable { var input: Empty }
    struct Reply: Decodable {
      struct Output: Decodable { var cleared: Bool }
      var output: Output
    }
    let body = try JSONEncoder().encode(Body(input: Empty()))
    let reply: Reply = try await decoded("/api/rpc/watch-push/clearToken", method: "POST", body: body, timeout: 10)
    guard reply.output.cleared else {
      throw APIError.message("The Mac didn’t clear the token")
    }
  }

  func defaultDirectory() async -> String? {
    let location: DefaultLocation? = try? await decoded("/api/location")
    return location?.directory
  }

  /// One file travelling with a prompt. The server takes it inline as a
  /// `data:` URL (`PromptInput.FileAttachment.uri`, up to 20 MB), so nothing
  /// has to be uploaded first and the Watch needs no phone.
  struct PromptAttachment: Sendable, Equatable {
    var data: Data
    var mime: String
    var name: String

    init(data: Data, mime: String = "image/png", name: String = "sketch.png") {
      self.data = data
      self.mime = mime
      self.name = name
    }
  }

  @discardableResult
  func prompt(sessionID: String, text: String, attachments: [PromptAttachment] = []) async throws -> String {
    let id = "msg_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    var body: [String: Any] = ["id": id, "text": text]
    if !attachments.isEmpty {
      body["files"] = attachments.map { attachment in
        [
          "uri": "data:\(attachment.mime);base64,\(attachment.data.base64EncodedString())",
          "name": attachment.name,
        ]
      }
    }
    _ = try await send(request(
      try url(path: "/api/session/\(sessionID)/prompt"),
      method: "POST",
      body: try Self.emptyBody(body),
      // An image rides inside the body; give a slow link room to finish it.
      timeout: attachments.isEmpty ? 30 : 60
    ))
    return id
  }

  /// Resolves the first address that answers /api/info with this token.
  static func connect(_ config: ServerConfig) async -> (config: ServerConfig, info: ServerInfo)? {
    for raw in config.urls {
      var candidate = config.normalized()
      candidate.urls = [raw]
      guard let info = try? await OpenCodeAPI(config: candidate).info() else { continue }
      var resolved = config.normalized()
      // Remember every address the server advertises. A new LAN lease or a
      // rotated tunnel URL then reconnects without pairing again; the address
      // that just answered stays first so the next attempt is instant.
      var merged = [raw]
      for advertised in info.urls ?? [] where !merged.contains(advertised) {
        merged.append(advertised)
      }
      for known in resolved.urls where !merged.contains(known) {
        merged.append(known)
      }
      resolved.urls = merged
      return (resolved, info)
    }
    return nil
  }
}

// MARK: - Pairing

struct PairingTarget: Sendable {
  var urls: [String]
  var code: String
  var name: String?
}

enum PairingLink {
  /// Reads the formats `opencode pair` produces: JSON `{"code","urls","name"}`,
  /// the opencode://pair deep link, or the https://opencode.ai/pair#<base64>
  /// page. Also accepts a bare code when a URL is supplied separately.
  static func parse(_ text: String, fallbackURL: String? = nil) -> PairingTarget? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.hasPrefix("{"), let data = text.data(using: .utf8) {
      struct Payload: Decodable { var code: String; var urls: [String]; var name: String? }
      if let payload = try? JSONDecoder().decode(Payload.self, from: data) {
        return PairingTarget(urls: payload.urls, code: payload.code, name: payload.name)
      }
    }
    if let components = URLComponents(string: text), let scheme = components.scheme?.lowercased() {
      let items = components.queryItems ?? []
      // `opencode pair` prints http(s)://host:port/auth/connect/<code>.
      if scheme == "http" || scheme == "https" {
        let parts = components.path.split(separator: "/", omittingEmptySubsequences: true)
        if parts.count >= 3, parts[0] == "auth", parts[1] == "connect" {
          var origin = components
          origin.path = ""
          origin.query = nil
          origin.fragment = nil
          if let base = origin.string {
            return PairingTarget(urls: [base], code: String(parts[2]), name: nil)
          }
        }
      }
      if scheme == "opencode" || scheme == "opencode-ios" {
        guard let code = items.first(where: { $0.name == "code" })?.value else { return nil }
        let urls = items.filter { $0.name == "url" }.compactMap(\.value)
        let name = items.first(where: { $0.name == "name" })?.value
        return PairingTarget(urls: urls, code: code, name: name)
      }
      if scheme == "https", components.host?.lowercased() == "opencode.ai", components.path == "/pair" {
        guard let fragment = components.percentEncodedFragment, let data = base64URL(fragment)?.data(using: .utf8) else { return nil }
        struct Payload: Decodable { var code: String; var urls: [String]; var name: String? }
        if let payload = try? JSONDecoder().decode(Payload.self, from: data) {
          return PairingTarget(urls: payload.urls, code: payload.code, name: payload.name)
        }
      }
    }
    if let fallbackURL, !text.isEmpty, !text.contains("://") {
      return PairingTarget(urls: [fallbackURL], code: text, name: nil)
    }
    return nil
  }

  private static func base64URL(_ text: String) -> String? {
    var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
    return String(data: Data(base64Encoded: base64) ?? Data(), encoding: .utf8)
  }

  private static func isLoopback(_ raw: String) -> Bool {
    guard let host = URLComponents(string: raw)?.host?.lowercased() else { return false }
    return host == "127.0.0.1" || host == "localhost" || host == "::1"
  }

  /// Spends a single-use pairing code at every listed address at once.
  static func redeem(_ target: PairingTarget) async -> (ServerConfig, ServerInfo)? {
    struct Redeemed: Decodable { var token: String; var deviceName: String? }
    for origin in target.urls where !origin.isEmpty {
      guard let components = URLComponents(string: origin.hasSuffix("/") ? String(origin.dropLast()) : origin),
            let base = components.url else { continue }
      let code = target.code.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? target.code
      guard let endpoint = URL(string: base.absoluteString + "/auth/connect/" + code) else { continue }
      var request = URLRequest(url: endpoint)
      request.timeoutInterval = 20
      request.setValue("Basic " + Data("opencode:".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
      guard let (data, response) = try? await URLSession.shared.data(for: request),
            let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
            let redeemed = try? JSONDecoder().decode(Redeemed.self, from: data) else { continue }
      let name = target.name ?? redeemed.deviceName ?? "OpenCode"
      var urls = [origin]
      var info: ServerInfo?
      if let fetched = try? await OpenCodeAPI(config: ServerConfig(name: name, urls: [origin], token: redeemed.token)).info() {
        info = fetched
        urls += (fetched.urls ?? []).filter { !urls.contains($0) }
      }
      // The watch has no VPN: a loopback or tailnet address that works on the
      // phone is useless there. Keep reachable-looking addresses first.
      let usable = urls.filter { !isLoopback($0) }
      let ordered = usable.isEmpty ? urls : usable
      let config = ServerConfig(name: name, urls: ordered, token: redeemed.token)
      return (config, info ?? ServerInfo(version: nil, hostname: nil))
    }
    return nil
  }
}


struct WatchPushStatus: Sendable, Equatable {
  var enabled: Bool
  /// When the Mac stops staying quiet after a desktop reply, if it is quiet.
  var quietUntil: Date?
}

struct DataEnvelope<T: Decodable & Sendable>: Decodable, Sendable {
  var data: T
}

struct DefaultLocation: Decodable, Sendable {
  var directory: String
}
