import Foundation
import WatchKit

enum HapticPattern {
  /// "o-pen-code": short, short, long. watchOS does not let an app choose the
  /// notification haptic, so this plays as the app comes forward from the tap.
  static func openCode() async {
    let device = WKInterfaceDevice.current()
    device.play(.click)
    try? await Task.sleep(for: .milliseconds(120))
    device.play(.click)
    try? await Task.sleep(for: .milliseconds(120))
    device.play(.notification)
  }
}
