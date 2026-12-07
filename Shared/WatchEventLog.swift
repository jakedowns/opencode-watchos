import Foundation

/// One failed action or connection, kept small and free of message text,
/// tokens, or server credentials so it is safe to send to the phone.
struct WatchEvent: Codable, Identifiable, Sendable, Equatable {
  var id: String
  var date: Date
  var kind: String
  var message: String
  var detail: String?

  init(id: String = UUID().uuidString, date: Date = Date(), kind: String, message: String, detail: String? = nil) {
    self.id = id
    self.date = date
    self.kind = kind
    self.message = message
    self.detail = detail
  }
}

enum WatchEventLog {
  private static let key = "watch.events.v1"
  private static let limit = 50

  static func load() -> [WatchEvent] {
    guard let data = UserDefaults.standard.data(forKey: key),
          let events = try? JSONDecoder().decode([WatchEvent].self, from: data) else { return [] }
    return events
  }

  static func append(_ event: WatchEvent) {
    var events = load()
    events.insert(event, at: 0)
    if events.count > limit { events = Array(events.prefix(limit)) }
    save(events)
  }

  static func save(_ events: [WatchEvent]) {
    let trimmed = Array(events.prefix(limit))
    guard let data = try? JSONEncoder().encode(trimmed) else { return }
    UserDefaults.standard.set(data, forKey: key)
  }

  static func clear() {
    UserDefaults.standard.removeObject(forKey: key)
  }
}
