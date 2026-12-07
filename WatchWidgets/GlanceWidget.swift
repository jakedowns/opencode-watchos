import SwiftUI
@preconcurrency import WidgetKit

@main
struct OCWatchWidgets: WidgetBundle {
  var body: some Widget {
    GlanceWidget()
  }
}

struct GlanceEntry: TimelineEntry {
  var date: Date
  var glance: WatchGlance

  var deepLink: URL? {
    if let id = glance.topSessionID {
      return URL(string: "ocwatch://session/\(id)")
    }
    return URL(string: "ocwatch://home")
  }
}

struct GlanceProvider: TimelineProvider {
  func placeholder(in context: Context) -> GlanceEntry {
    GlanceEntry(date: Date(), glance: WatchGlance(needsYou: 2, working: 1, topTitle: "Apple Watch client", topRequest: "bash npm run build"))
  }

  func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
    completion(GlanceEntry(date: Date(), glance: WidgetBridge.glance()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
    // Read the glance the Watch app wrote, then sleep. The complication must
    // not wake the network on its own; the app reloads timelines after a poll,
    // and push will do the same once it lands.
    let entry = GlanceEntry(date: Date(), glance: WidgetBridge.glance())
    completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60))))
  }
}

struct GlanceWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OCWatchGlance", provider: GlanceProvider()) { entry in
      GlanceView(entry: entry)
        .containerBackground(for: .widget) {
          Color(red: 0.07, green: 0.07, blue: 0.07)
        }
    }
    .configurationDisplayName("OpenCode")
    .description("Sessions and requests waiting for you.")
    .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
  }
}

struct GlanceView: View {
  @Environment(\.widgetFamily) private var family
  let entry: GlanceEntry

  private let accent = Color(red: 0.98, green: 0.698, blue: 0.514)
  private let ok = Color(red: 0.56, green: 0.85, blue: 0.60)

  var body: some View {
    Group {
      switch family {
      case .accessoryInline:
        Text("OpenCode: \(entry.glance.headline)")
      case .accessoryCircular:
        circular
      case .accessoryCorner:
        corner
      default:
        rectangular
      }
    }
    .widgetURL(entry.deepLink)
  }

  private var circular: some View {
    ZStack {
      AccessoryWidgetBackground()
      VStack(spacing: 0) {
        Image(systemName: entry.glance.needsYou > 0 ? "hand.raised.fill" : "terminal.fill")
          .font(.system(size: 11, weight: .semibold))
        Text(entry.glance.needsYou > 0 ? "\(entry.glance.needsYou)" : "OK")
          .font(.system(size: 16, weight: .bold, design: .rounded))
      }
      .foregroundStyle(entry.glance.needsYou > 0 ? accent : ok)
    }
    .widgetAccentable()
  }

  private var rectangular: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 3) {
        Image(systemName: "terminal.fill").font(.system(size: 9))
        Text("OPENCODE").font(.system(size: 9, weight: .semibold, design: .monospaced))
      }
      .foregroundStyle(accent)
      .widgetAccentable()

      Text(entry.glance.headline)
        .font(.system(size: 15, weight: .semibold, design: .rounded))
        .foregroundStyle(entry.glance.needsYou > 0 ? accent : .primary)

      if let request = entry.glance.topRequest {
        Text(request).font(.system(size: 11)).lineLimit(1).foregroundStyle(.secondary)
      } else if let title = entry.glance.topTitle {
        Text(title).font(.system(size: 11)).lineLimit(1).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var corner: some View {
    Gauge(value: Double(min(entry.glance.needsYou, 9)), in: 0...9) {
      Image(systemName: "hand.raised.fill")
    } currentValueLabel: {
      Text("\(entry.glance.needsYou)")
        .font(.system(size: 13, weight: .bold, design: .rounded))
    }
    .gaugeStyle(.accessoryCircular)
    .tint(accent)
    .widgetCurvesContent()
    .widgetLabel {
      Text(entry.glance.headline)
    }
  }
}
