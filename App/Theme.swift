import SwiftUI

enum OCPhone {
  @MainActor static var accent: Color { AccentStore.shared.color }
  static let canvas = Color(red: 0.0706, green: 0.0706, blue: 0.0706)
  static let card = Color(red: 0.11, green: 0.11, blue: 0.11)
  static let text = Color(red: 0.95, green: 0.95, blue: 0.95)
  static let weak = Color(red: 0.62, green: 0.62, blue: 0.62)
  static let dim = Color(red: 0.42, green: 0.42, blue: 0.42)
  static let danger = Color(red: 1.0, green: 0.45, blue: 0.42)
  static let ok = Color(red: 0.56, green: 0.85, blue: 0.60)

  /// OpenMono everywhere: headings, body and buttons share one voice.
  static func body(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
    .custom(openMono(weight), size: size)
  }

  static func mono(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
    .custom(openMono(weight), size: size)
  }

  private static func openMono(_ weight: Font.Weight) -> String {
    switch weight {
    case .light, .thin, .ultraLight: OpenMonoFont.regular
    case .medium: OpenMonoFont.medium
    case .semibold: OpenMonoFont.semibold
    case .bold, .heavy, .black: OpenMonoFont.bold
    default: OpenMonoFont.regular
    }
  }
}

extension View {
  func phoneCard() -> some View {
    self
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 20, style: .continuous)
          .fill(OCPhone.card)
          .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
              .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
          )
      )
  }
}
