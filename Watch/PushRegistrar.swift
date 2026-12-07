import Foundation
import UserNotifications
import WatchKit

/// Requests notification permission, registers the Watch with APNs and hands
/// the token to the iPhone. The token is not a secret key, but it is unique to
/// this Watch and environment.
@MainActor
final class PushRegistrar: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate {
  enum Status: Equatable {
    case idle
    case requesting
    case on
    case denied
    case failed(String)
  }

  static private(set) var shared: PushRegistrar?

  private(set) var status: Status = .idle
  private(set) var token: String?
  private let tokenKey = "watch.apns.token"

  override init() {
    super.init()
    Self.shared = self
    UNUserNotificationCenter.current().delegate = self
    token = UserDefaults.standard.string(forKey: tokenKey)
    if token != nil { status = .on }
  }

  var statusText: String {
    switch status {
    case .idle: token == nil ? "Off" : "On"
    case .requesting: "Requesting permission…"
    case .on: "On"
    case .denied: "Notifications are off in Settings"
    case let .failed(message): message
    }
  }

  /// The iPhone may have missed the first hand-off (or been reinstalled).
  func resendToken() {
    guard let token else { return }
    WatchConfigReceiver.shared.sendPushToken(token)
  }

  /// Ask once, automatically, so enabling push does not depend on finding
  /// the settings sheet. A denial is left alone; the sheet can ask again.
  func requestIfNeeded() {
    guard token == nil else { return }
    let key = "watch.push.prompted"
    guard !UserDefaults.standard.bool(forKey: key) else { return }
    UserDefaults.standard.set(true, forKey: key)
    Task { await enable() }
  }

  func enable() async {
    status = .requesting
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    do {
      let granted = try await center.requestAuthorization(options: [.alert, .sound])
      guard granted else {
        status = .denied
        return
      }
      WKApplication.shared().registerForRemoteNotifications()
    } catch {
      status = .failed(error.localizedDescription)
    }
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let userInfo = response.notification.request.content.userInfo
    let sessionID = (userInfo["sessionID"] as? String) ?? (userInfo["sessionId"] as? String)
    if let sessionID {
      Task { @MainActor in
        await HapticPattern.openCode()
        SessionRouter.shared.route(sessionID)
      }
    }
    completionHandler()
  }

  /// Show a banner and play the sound even while the app is in the foreground.
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound])
  }

  nonisolated func didRegisterForRemoteNotifications(withDeviceToken deviceToken: Data) {
    let token = deviceToken.map { String(format: "%02x", $0) }.joined()
    Task { @MainActor in
      self.token = token
      self.status = .on
      UserDefaults.standard.set(token, forKey: self.tokenKey)
      WatchConfigReceiver.shared.sendPushToken(token)
    }
  }

  nonisolated func didFailToRegisterForRemoteNotificationsWithError(_ error: any Error) {
    let message = error.localizedDescription
    Task { @MainActor in self.status = .failed(message) }
  }
}
