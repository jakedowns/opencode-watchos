import SwiftUI

struct WatchLogSheet: View {
  let events: [WatchEvent]
  var onClear: () -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        if events.isEmpty {
          Text("No Watch errors yet.")
            .foregroundStyle(OCPhone.weak)
            .listRowBackground(OCPhone.card)
        }
        ForEach(events) { event in
          VStack(alignment: .leading, spacing: 4) {
            HStack {
              Text(event.kind.uppercased())
                .font(OCPhone.mono(10))
                .foregroundStyle(event.kind == "trace" ? OCPhone.dim : OCPhone.accent)
              Spacer()
              Text(event.date.formatted(date: .abbreviated, time: .standard))
                .font(OCPhone.mono(10, weight: .regular))
                .foregroundStyle(OCPhone.dim)
            }
            Text(event.message)
              .font(.system(size: 14, weight: event.kind == "trace" ? .regular : .medium))
              .foregroundStyle(event.kind == "trace" ? OCPhone.weak : OCPhone.text)
              .fixedSize(horizontal: false, vertical: true)
            if let detail = event.detail, !detail.isEmpty {
              Text(detail)
                .font(OCPhone.mono(11, weight: .regular))
                .foregroundStyle(OCPhone.weak)
            }
          }
          .padding(.vertical, 4)
          .listRowBackground(OCPhone.card)
        }
      }
      .scrollContentBackground(.hidden)
      .background(OCPhone.canvas)
      .navigationTitle("Watch log")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Done") { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
          ShareLink(item: exportText)
            .disabled(events.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) {
          Button("Clear", role: .destructive, action: onClear)
            .disabled(events.isEmpty)
        }
      }
    }
  }

  private var exportText: String {
    events.map { event in
      let date = event.date.formatted(date: .abbreviated, time: .standard)
      return "[\(date)] \(event.kind): \(event.message)\(event.detail.map { " — \($0)" } ?? "")"
    }
    .joined(separator: "\n")
  }
}
