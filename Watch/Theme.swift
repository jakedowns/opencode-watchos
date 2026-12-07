import SwiftUI

/// The OpenCode dark palette, from the mobile theme packs.
enum OC {
  static let canvas = Color(red: 0.0706, green: 0.0706, blue: 0.0706)   // #121212
  static let surface = Color(red: 0.113, green: 0.113, blue: 0.113)    // #1d1d1d
  static let surfaceHigh = Color(red: 0.161, green: 0.161, blue: 0.161)
  static let accent = Color(red: 0.9804, green: 0.698, blue: 0.5137)   // #fab283
  static let text = Color(red: 0.945, green: 0.945, blue: 0.945)
  static let weak = Color(red: 0.639, green: 0.639, blue: 0.639)
  static let dim = Color(red: 0.435, green: 0.435, blue: 0.435)
  static let danger = Color(red: 1.0, green: 0.45, blue: 0.42)
  static let ok = Color(red: 0.56, green: 0.85, blue: 0.60)
  static let border = Color.white.opacity(0.08)

  static func title(_ size: CGFloat = 15) -> Font { .system(size: size, weight: .semibold, design: .monospaced) }
  static func body(_ size: CGFloat = 14) -> Font { .system(size: size, weight: .regular) }
  static func meta(_ size: CGFloat = 11) -> Font { .system(size: size, weight: .medium, design: .monospaced) }
}

extension View {
  func ocCard() -> some View {
    self
      .padding(.horizontal, 10)
      .padding(.vertical, 9)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .fill(OC.surface)
          .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
              .strokeBorder(OC.border, lineWidth: 1)
          )
      )
  }
}

struct StatusDot: View {
  var state: RunState
  var size: CGFloat = 7

  var body: some View {
    Circle()
      .fill(color)
      .frame(width: size, height: size)
      .shadow(color: color.opacity(state == .working || state == .needsYou ? 0.8 : 0), radius: 4)
  }

  private var color: Color {
    switch state {
    case .needsYou: OC.accent
    case .working: OC.ok
    case .idle: OC.dim
    case .interrupted: OC.weak
    case .failed: OC.danger
    }
  }
}
