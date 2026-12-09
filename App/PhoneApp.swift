import SwiftUI

@main
struct PhoneApp: App {
  @State private var model = PhoneModel()

  init() {
    OpenMonoFont.register()
  }

  var body: some Scene {
    WindowGroup {
      ContentView(model: model)
        .tint(OCPhone.accent)
        .preferredColorScheme(.dark)
    }
  }
}
