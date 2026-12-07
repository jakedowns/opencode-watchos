import SwiftUI

@main
struct OCWatchApp: App {
  init() {
    WatchConfigReceiver.shared.activate()
  }

  var body: some Scene {
    WindowGroup {
      RootView()
    }
  }
}
