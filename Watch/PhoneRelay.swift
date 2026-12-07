import Foundation
import WatchConnectivity

/// Asks the paired iPhone for a snapshot over WatchConnectivity. The Watch
/// keeps its direct client for the moment the phone is away or does not answer.
@MainActor
final class PhoneRelay {
  static let shared = PhoneRelay()

  var isReachable: Bool {
    WCSession.isSupported()
      && WCSession.default.activationState == .activated
      && WCSession.default.isReachable
  }

  func snapshot() async -> WatchSnapshot? {
    guard isReachable else { return nil }
    let session = WCSession.default
    return await withCheckedContinuation { continuation in
      let box = SnapshotReply(continuation)
      session.sendMessage(["request": "snapshot"], replyHandler: { reply in
        guard let data = reply["snapshot"] as? Data,
              let snapshot = try? JSONDecoder().decode(WatchSnapshot.self, from: data) else {
          box.finish(nil)
          return
        }
        box.finish(snapshot)
      }, errorHandler: { _ in
        box.finish(nil)
      })
      DispatchQueue.global().asyncAfter(deadline: .now() + 4) {
        box.finish(nil)
      }
    }
  }
}

private final class SnapshotReply: @unchecked Sendable {
  private let lock = NSLock()
  private var done = false
  private let continuation: CheckedContinuation<WatchSnapshot?, Never>

  init(_ continuation: CheckedContinuation<WatchSnapshot?, Never>) {
    self.continuation = continuation
  }

  func finish(_ value: WatchSnapshot?) {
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
