import SwiftUI

struct RootView: View {
  @State private var model = WatchModel()
  @State private var path = NavigationPath()
  @State private var pendingSessionID: String?
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    NavigationStack(path: $path) {
      Group {
        if model.config == nil {
          SetupView(model: model)
        } else {
          HomeView(model: model) { snapshot in path.append(snapshot) }
            .navigationDestination(for: SessionSnapshot.self) { snapshot in
              SessionDetailView(sessionID: snapshot.id, fallback: snapshot, model: model)
            }
        }
      }
      .background(OC.canvas)
    }
    .tint(OC.accent)
    .preferredColorScheme(.dark)
    .task(id: "\(model.config?.urls.first ?? "")|\(model.cadence.rawValue)") {
      guard model.config != nil else { return }
      await model.refresh(force: true)
      #if DEBUG
      let demo = Demo.screen
      if path.isEmpty, demo == "session", let snapshot = model.needsYou.first ?? model.snapshots.first {
        path.append(snapshot)
      } else if path.isEmpty, demo == "form", model.snapshots.count > 1 {
        path.append(model.snapshots[1])
      }
      #endif
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(model.nextPollDelay))
        guard !Task.isCancelled else { return }
        await model.refresh()
      }
    }
    .onChange(of: scenePhase) { _, phase in
      guard phase == .active else { return }
      Task { await model.refresh(force: true) }
    }
    .onReceive(NotificationCenter.default.publisher(for: .openCodeConfigChanged)) { _ in
      model.reload()
      Task { await model.refresh(force: true) }
    }
    .onReceive(NotificationCenter.default.publisher(for: .openCodeCadenceChanged)) { _ in
      model.reloadCadence()
    }
    .onOpenURL { url in
      guard url.scheme == "ocwatch" else { return }
      if url.host == "session", let id = url.pathComponents.dropFirst().first {
        pendingSessionID = id
        openPendingSession()
      } else {
        path = NavigationPath()
      }
    }
    .onChange(of: model.snapshots) { _, _ in openPendingSession() }
  }

  private func openPendingSession() {
    guard let id = pendingSessionID,
          let snapshot = model.snapshots.first(where: { $0.id == id }) else { return }
    pendingSessionID = nil
    path.append(snapshot)
  }
}
