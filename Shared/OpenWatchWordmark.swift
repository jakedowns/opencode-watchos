import SwiftUI

/// The OpenWatch wordmark, a sibling of the OpenCode one: cut on the same
/// grid of 4x7 modules, one module of stroke, every edge on the grid, no
/// curves and no diagonals. `w` takes five modules, because two valleys do
/// not fit in four without a diagonal.
///
/// Drawn from merged runs rather than a font, so it stays crisp at any size.
struct OpenWatchWordmark: View {
  var color: Color = .primary

  var body: some View {
    Canvas { context, size in
      let module = size.width / CGFloat(Self.modulesWide)
      for run in Self.runs {
        let rect = CGRect(
          x: CGFloat(run.x) * module,
          y: CGFloat(run.y) * module,
          width: CGFloat(run.width) * module,
          height: module
        )
        context.fill(Path(rect), with: .color(color))
      }
    }
    .aspectRatio(CGFloat(Self.modulesWide) / CGFloat(Self.modulesHigh), contentMode: .fit)
    .accessibilityElement()
    .accessibilityLabel("OpenWatch")
  }

  private static let modulesWide = 45
  private static let modulesHigh = 7

  /// Filled runs: column, row, width - all in modules.
  private static let runs: [(x: Int, y: Int, width: Int)] = [
    (0, 1, 4), (0, 2, 1), (3, 2, 1), (0, 3, 1), (3, 3, 1), (0, 4, 1), (3, 4, 1), (0, 5, 4),
    (5, 1, 4), (5, 2, 1), (8, 2, 1), (5, 3, 1), (8, 3, 1), (5, 4, 1), (8, 4, 1), (5, 5, 4),
    (5, 6, 1), (10, 1, 4), (10, 2, 1), (13, 2, 1), (10, 3, 4), (10, 4, 1), (10, 5, 4), (15, 1, 3),
    (15, 2, 1), (18, 2, 1), (15, 3, 1), (18, 3, 1), (15, 4, 1), (18, 4, 1), (15, 5, 1), (18, 5, 1),
    (20, 1, 1), (24, 1, 1), (20, 2, 1), (24, 2, 1), (20, 3, 1), (22, 3, 1), (24, 3, 1), (20, 4, 1),
    (22, 4, 1), (24, 4, 1), (21, 5, 1), (23, 5, 1), (26, 1, 4), (29, 2, 1), (26, 3, 4), (26, 4, 1),
    (29, 4, 1), (26, 5, 4), (32, 0, 1), (31, 1, 4), (32, 2, 1), (32, 3, 1), (32, 4, 1), (32, 5, 1),
    (36, 1, 4), (36, 2, 1), (36, 3, 1), (36, 4, 1), (36, 5, 4), (41, 0, 1), (41, 1, 3), (41, 2, 1),
    (44, 2, 1), (41, 3, 1), (44, 3, 1), (41, 4, 1), (44, 4, 1), (41, 5, 1), (44, 5, 1),
  ]
}
