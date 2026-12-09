import SwiftUI

struct RootView: View {
  @State private var model = WatchModel()
  @State private var path = NavigationPath()
  @State private var pendingSessionID: String?
  @State private var resolvingSession = false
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
    .buttonBorderShape(.roundedRectangle(radius: OC.corner))
    .preferredColorScheme(.dark)
    .task(id: "\(model.config?.urls.first ?? "")|\(model.cadence.rawValue)") {
      guard model.config != nil else { return }
      PushRegistrar.shared?.resendToken()
      PushRegistrar.shared?.requestIfNeeded()
      // Ship the previous run's breadcrumbs before this one can crash.
      WatchConfigReceiver.shared.sendEvents(WatchEventLog.load())
      await model.refresh(force: true)
      #if DEBUG
      let demo = Demo.screen
      if path.isEmpty, demo == "session", let snapshot = model.needsYou.first ?? model.snapshots.first {
        path.append(snapshot)
      } else if path.isEmpty, demo == "multi",
                let snapshot = model.snapshots.first(where: { candidate in
                  candidate.forms.contains { form in
                    (form.fields ?? []).contains { $0.type == "multiselect" }
                  }
                }) {
        path.append(snapshot)
      } else if path.isEmpty, demo == "reply" || demo == "sketch" || demo == "attach",
                let snapshot = model.snapshots.first(where: { !$0.needsYou }) {
        path.append(snapshot)
      } else if path.isEmpty, demo == "form",
                let snapshot = model.snapshots.first(where: { candidate in
                  candidate.forms.contains { form in
                    (form.fields ?? []).contains { field in
                      field.type == "string" && (field.options?.isEmpty == false)
                    }
                  }
                }) {
        path.append(snapshot)
      } else if path.isEmpty, demo == "actions",
                let source = model.snapshots.first(where: { !$0.needsYou }) {
        // A bare detail screen, so the action buttons are on screen for a shot.
        var bare = source
        bare.session.id = source.session.id + "-actions"
        bare.preview = nil
        bare.userPreview = nil
        bare.permissions = []
        bare.forms = []
        bare.state = .working
        path.append(bare)
      } else if path.isEmpty, demo == "plain",
                let snapshot = model.snapshots.first(where: { !$0.needsYou && $0.state == .working }) {
        path.append(snapshot)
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
      model.markSeen(opening: true)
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
    .onReceive(NotificationCenter.default.publisher(for: .openCodeSessionRequested)) { _ in
      openRoutedSession()
    }
    .onAppear {
      model.markSeen(opening: true)
      openRoutedSession()
    }
  }

  private func openRoutedSession() {
    guard let id = SessionRouter.shared.take() else { return }
    pendingSessionID = id
    openPendingSession()
  }

  private func openPendingSession() {
    guard !resolvingSession, let id = pendingSessionID else { return }
    if let snapshot = model.snapshots.first(where: { $0.id == id }) {
      pendingSessionID = nil
      path.append(snapshot)
      return
    }
    resolvingSession = true
    Task {
      await model.refresh(force: true)
      if let snapshot = model.snapshots.first(where: { $0.id == id }) {
        pendingSessionID = nil
        path.append(snapshot)
      } else {
        // The hook resolves subagents to their root; a truly unknown id just
        // leaves the user on Home after one refresh.
        pendingSessionID = nil
      }
      resolvingSession = false
    }
  }
}
