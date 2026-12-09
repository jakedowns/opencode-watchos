import SwiftUI

/// The OpenCode dark palette, from the mobile theme packs.
enum OC {
  static let canvas = Color(red: 0.0706, green: 0.0706, blue: 0.0706)   // #121212
  static let surface = Color(red: 0.113, green: 0.113, blue: 0.113)    // #1d1d1d
  static let surfaceHigh = Color(red: 0.161, green: 0.161, blue: 0.161)
  /// Reads the shared store, so a new colour repaints every screen.
  @MainActor static var accent: Color { AccentStore.shared.color }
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

/// A full-width capsule with genuinely centred content. The built-in bordered
/// styles inset their label asymmetrically on watchOS, which left "Reply" and
/// friends ~20pt left of centre.
struct OCCapsuleButtonStyle: ButtonStyle {
  var fill: Color
  var text: Color
  var stroke: Color? = nil
  /// Extra height for a primary action: Reply sits twice as tall as Stop.
  var verticalPadding: CGFloat = 9

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .frame(maxWidth: .infinity)
      .padding(.vertical, verticalPadding)
      .background(
        Capsule()
          .fill(fill)
          .overlay(
            Capsule().strokeBorder(stroke ?? .clear, lineWidth: stroke == nil ? 0 : 1)
          )
      )
      .foregroundStyle(text)
      .opacity(configuration.isPressed ? 0.7 : 1)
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
