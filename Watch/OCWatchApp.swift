import SwiftUI

@main
struct OCWatchApp: App {
  @WKApplicationDelegateAdaptor(PushRegistrar.self) private var pushDelegate

  init() {
    OpenMonoFont.register()
    WatchConfigReceiver.shared.activate()
  }

  var body: some Scene {
    WindowGroup {
      RootView()
    }
  }
}
