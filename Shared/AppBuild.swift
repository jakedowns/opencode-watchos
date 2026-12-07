import Foundation

/// The running app's marketing version and build number. Each target reads its
/// own bundle, so the Watch shows the Watch build and the iPhone the iPhone build.
enum AppBuild {
  static var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
  }

  static var number: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
  }

  static var display: String { "\(version) (\(number))" }
}
