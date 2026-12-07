import SwiftUI

@main
struct PhoneApp: App {
  @State private var model = PhoneModel()

  var body: some Scene {
    WindowGroup {
      ContentView(model: model)
        .tint(OCPhone.accent)
        .preferredColorScheme(.dark)
    }
  }
}
