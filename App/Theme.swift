import SwiftUI

enum OCPhone {
  static let accent = Color(red: 0.9804, green: 0.698, blue: 0.5137)
  static let canvas = Color(red: 0.0706, green: 0.0706, blue: 0.0706)
  static let card = Color(red: 0.11, green: 0.11, blue: 0.11)
  static let text = Color(red: 0.95, green: 0.95, blue: 0.95)
  static let weak = Color(red: 0.62, green: 0.62, blue: 0.62)
  static let dim = Color(red: 0.42, green: 0.42, blue: 0.42)
  static let danger = Color(red: 1.0, green: 0.45, blue: 0.42)
  static let ok = Color(red: 0.56, green: 0.85, blue: 0.60)

  static func mono(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
    .system(size: size, weight: weight, design: .monospaced)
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
