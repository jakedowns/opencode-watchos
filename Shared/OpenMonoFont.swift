import CoreText
import Foundation

/// OpenMono, the typeface OpenCode is set in: an Iosevka build with a wider
/// cell, a dotted zero and its own ligatures. Bundled as TTF under the SIL
/// Open Font License (see Fonts/OFL.txt).
///
/// The generated Info.plist can't carry a font array, so the files are
/// registered at launch, before the first view is built. `Font.custom` takes
/// PostScript names here because Medium and SemiBold are separate families in
/// the font's name table.
enum OpenMonoFont {
  static let regular = "OpenMono-Regular"
  static let medium = "OpenMono-Medium"
  static let semibold = "OpenMono-SemiBold"
  static let bold = "OpenMono-Bold"
  static let italic = "OpenMono-Italic"

  private static let files = ["Regular", "Medium", "SemiBold", "Bold", "Italic"]

  /// Idempotent: registering an already-registered file is a no-op we ignore,
  /// which keeps this free of mutable global state under strict concurrency.
  static func register() {
    for file in files {
      guard
        let url = Bundle.main.url(forResource: "OpenMono-\(file)", withExtension: "ttf")
      else { continue }
      CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
  }
}