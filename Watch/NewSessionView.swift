import SwiftUI

struct NewSessionView: View {
  @Bindable var model: WatchModel
  var onCreated: (SessionSnapshot) -> Void
  @Environment(\.dismiss) private var dismiss

  @State private var directories: [String] = []
  @State private var directory: String?
  @State private var prompt = ""
  @State private var starting = false
  @State private var error: String?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 9) {
        Text("New session")
          .font(OC.title(15))
        Text("Pick a project, then say what to do. The agent starts right away.")
          .font(OC.body(11))
          .foregroundStyle(OC.weak)
          .fixedSize(horizontal: false, vertical: true)

        if directories.isEmpty {
          Text("No projects yet. Start one in the iPhone app or OpenCode on your Mac.")
            .font(OC.body(11))
            .foregroundStyle(OC.weak)
            .ocCard()
        } else {
          VStack(alignment: .leading, spacing: 6) {
            Text("PROJECT").font(OC.meta(9)).tracking(1.2).foregroundStyle(OC.dim)
            ForEach(directories, id: \.self) { path in
              Button {
                directory = path
              } label: {
                HStack(spacing: 6) {
                  Image(systemName: directory == path ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 9))
                  VStack(alignment: .leading, spacing: 0) {
                    Text(URL(fileURLWithPath: path).lastPathComponent)
                      .font(OC.meta(12))
                      .lineLimit(1)
                    Text(parent(path))
                      .font(OC.meta(9))
                      .foregroundStyle(OC.dim)
                      .lineLimit(1)
                  }
                  Spacer(minLength: 0)
                }
                .foregroundStyle(directory == path ? OC.accent : OC.text)
              }
              .buttonStyle(.plain)
              .padding(.vertical, 2)
            }
          }
          .ocCard()
        }

        TextFieldLink(prompt: Text("Ask OpenCode…"), label: {
          VStack(alignment: .leading, spacing: 2) {
            Text("PROMPT").font(OC.meta(9)).tracking(1.2).foregroundStyle(OC.dim)
            Text(prompt.isEmpty ? "Dictate or scribble" : prompt)
              .font(OC.meta(11))
              .foregroundStyle(prompt.isEmpty ? OC.dim : OC.text)
              .lineLimit(2)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .ocCard()
        }, onSubmit: { prompt = $0 })

        if let error {
          Text(error).font(OC.meta(10)).foregroundStyle(OC.danger)
        }

        Button {
          start()
        } label: {
          HStack(spacing: 5) {
            if starting { ProgressView().controlSize(.mini) }
            Text(starting ? "Starting…" : "Start")
          }
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(OC.accent)
        .foregroundStyle(.black)
        .disabled(starting || directory == nil || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      .padding(.horizontal, 2)
      .padding(.bottom, 10)
    }
    .background(OC.canvas)
    .task {
      if directories.isEmpty {
        if model.snapshots.isEmpty { await model.refresh(force: true) }
        directories = model.recentDirectories
        if let fallback = await model.defaultDirectory(), !directories.contains(fallback) {
          directories.append(fallback)
        }
        directory = directories.first
      }
    }
  }

  private func parent(_ path: String) -> String {
    let url = URL(fileURLWithPath: path)
    let parent = url.deletingLastPathComponent().lastPathComponent
    return parent.isEmpty ? path : "…/" + parent
  }

  private func start() {
    guard !starting, let directory, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    starting = true
    error = nil
    Task {
      if let snapshot = await model.createSession(directory: directory, text: prompt) {
        starting = false
        dismiss()
        onCreated(snapshot)
      } else {
        starting = false
        error = model.errorText ?? "Couldn’t start that session"
      }
    }
  }
}
