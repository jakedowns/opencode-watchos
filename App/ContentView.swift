import UIKit
import SwiftUI

struct ContentView: View {
  @Bindable var model: PhoneModel
  @State private var showPaste = false
  @State private var showScan = false
  @State private var showManual = false
  @State private var showLog = false
  @Environment(\.scenePhase) private var scenePhase
  @State private var showClearToken = false

  var body: some View {
    ZStack {
      OCPhone.canvas.ignoresSafeArea()
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          hero
          if model.isConfigured {
            serverCard
            watchCard
            refreshCard
            appearanceCard
            if let token = model.pushToken {
              pushCard(token)
            }
            watchLogCard
            actions
          } else {
            getStarted
          }
          footer
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 28)
      }
    }
    .sheet(isPresented: $showPaste) {
      PastePairingView(model: model)
    }
    .sheet(isPresented: $showScan) {
      ScanPairingView(model: model)
    }
    .sheet(isPresented: $showManual) {
      ManualPairingView(model: model)
    }
    .buttonBorderShape(.roundedRectangle(radius: 8))
    .onChange(of: scenePhase) { _, phase in
      // Coming back from the background is the cheap moment to re-check every
      // stored address, so a new LAN lease reconnects without re-pairing.
      guard phase == .active, model.isConfigured else { return }
      Task { await model.verify() }
    }
    .onAppear {
      #if DEBUG
      if ProcessInfo.processInfo.environment["OC_RESTORE_TEST"] == "1" {
        Task { await model.restoreFromWatch() }
      }
      if ProcessInfo.processInfo.environment["OC_DEMO_LOG"] == "1" { showLog = true }
      #endif
    }
    .sheet(isPresented: $showLog) {
      WatchLogSheet(events: model.watchEvents) {
        model.clearWatchLog()
      }
    }
  }

  private var hero: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        ZStack {
          RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OCPhone.accent.opacity(0.15))
          Text(">_").font(OCPhone.mono(17, weight: .heavy)).foregroundStyle(OCPhone.accent)
        }
        .frame(width: 44, height: 44)
        Text("OpenWatch").font(OCPhone.mono(19)).foregroundStyle(OCPhone.text)
        Spacer()
      }
      Text("Your sessions, on your wrist.")
        .font(OCPhone.body(28, weight: .semibold))
        .foregroundStyle(OCPhone.text)
      Text("Pair once here, then approve tools, answer questions and reply from the Watch.")
        .font(OCPhone.body(15))
        .foregroundStyle(OCPhone.weak)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var getStarted: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 12) {
        stepRow("1", Text("Run \(Text("opencode pair").font(OCPhone.mono(13, weight: .medium)).foregroundStyle(OCPhone.accent)) in a terminal on the Mac."))
        stepRow("2", Text("Scan the QR code, or paste the pairing link."))
        stepRow("3", Text("Open the Watch app. It fills itself in."))
      }
      .phoneCard()

      Button {
        showScan = true
      } label: {
        Label("Scan QR code", systemImage: "qrcode.viewfinder")
          .font(OCPhone.body(16, weight: .semibold))
          .frame(maxWidth: .infinity)
          .padding(.vertical, 4)
      }
      .buttonStyle(.borderedProminent)
      .tint(OCPhone.accent)
      .foregroundStyle(.black)

      Button {
        showPaste = true
      } label: {
        Label("Paste pairing link", systemImage: "doc.on.clipboard")
          .font(OCPhone.body(16, weight: .medium))
          .frame(maxWidth: .infinity)
          .padding(.vertical, 4)
      }
      .buttonStyle(.bordered)
      .tint(OCPhone.accent)

      Button {
        Task { await model.restoreFromWatch() }
      } label: {
        HStack(spacing: 7) {
          if model.restoring { ProgressView().controlSize(.small) }
          Text(model.restoring ? "Asking the Watch…" : "Restore from Watch")
        }
        .font(OCPhone.body(16, weight: .medium))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
      }
      .buttonStyle(.bordered)
      .tint(OCPhone.accent)
      .disabled(model.restoring)

      if let error = model.restoreError {
        Text(error)
          .font(OCPhone.body(13))
          .foregroundStyle(OCPhone.danger)
          .fixedSize(horizontal: false, vertical: true)
      }

      Button("Set up manually") { showManual = true }
        .font(OCPhone.body(14, weight: .medium))
        .foregroundStyle(OCPhone.weak)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2)
    }
  }

  private var serverCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("SERVER").font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.dim)
        Spacer()
        statusPill
      }
      if let config = model.config {
        Text(config.displayName).font(OCPhone.body(19, weight: .semibold)).foregroundStyle(OCPhone.text)
        HStack(spacing: 6) {
          Text(config.displayAddress).font(OCPhone.mono(12, weight: .regular)).foregroundStyle(OCPhone.weak)
          if config.urls.count > 1 {
            Text("· \(config.urls.count) addresses")
              .font(OCPhone.mono(11, weight: .regular))
              .foregroundStyle(OCPhone.dim)
          }
          if let version = model.info?.version {
            Text("·").foregroundStyle(OCPhone.dim)
            Text("v\(version)").font(OCPhone.mono(12, weight: .regular)).foregroundStyle(OCPhone.dim)
          }
        }
      }
      if case let .failed(message) = model.status {
        Text(message).font(OCPhone.body(13)).foregroundStyle(OCPhone.danger)
          .fixedSize(horizontal: false, vertical: true)
        Button("Try again") { Task { await model.verify() } }
          .font(OCPhone.body(13, weight: .medium))
          .buttonStyle(.bordered)
          .tint(OCPhone.accent)
      }
    }
    .phoneCard()
  }

  private var watchCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("APPLE WATCH").font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.dim)
        Spacer()
        Image(systemName: model.watch.reachable ? "checkmark.circle.fill" : "applewatch")
          .foregroundStyle(model.watch.reachable ? OCPhone.ok : OCPhone.weak)
      }
      Text(model.watch.summary).font(OCPhone.body(15, weight: .medium)).foregroundStyle(OCPhone.text)
      if let sent = model.sentToWatchAt {
        Text("Sent \(sent.formatted(date: .omitted, time: .shortened))")
          .font(OCPhone.mono(11, weight: .regular))
          .foregroundStyle(OCPhone.dim)
      }
      if !model.watch.reachable && model.watch.installed {
        Button("Send again") { model.resendToWatch() }
          .font(OCPhone.body(13, weight: .medium))
          .buttonStyle(.bordered)
          .tint(OCPhone.accent)
      }
    }
    .phoneCard()
  }

  private func pushCard(_ token: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("WATCH PUSH").font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.dim)
      Text("Tap Update Mac token to hand this Watch’s token to the Mac. Do it again after reinstalling the Watch app.")
        .font(OCPhone.body(13))
        .foregroundStyle(OCPhone.weak)
        .fixedSize(horizontal: false, vertical: true)
      Text("Ends with \(token.suffix(6))")
        .font(OCPhone.mono(10, weight: .regular))
        .foregroundStyle(OCPhone.dim)
      Toggle("Watch notifications", isOn: Binding(
        get: { model.notificationsEnabled },
        set: { model.setNotifications($0) }
      ))
      .font(OCPhone.body(14, weight: .medium))
      .tint(OCPhone.accent)
      .disabled(model.notificationsBusy)

      if let quietUntil = model.quietUntil, quietUntil > Date() {
        Text("Quiet until \(quietUntil.formatted(date: .omitted, time: .shortened)) while you’re at the Mac")
          .font(OCPhone.body(12))
          .foregroundStyle(OCPhone.dim)
          .fixedSize(horizontal: false, vertical: true)
      }

      if let error = model.notificationsError {
        Text(error).font(OCPhone.body(12)).foregroundStyle(OCPhone.danger)
      }

      HStack(spacing: 8) {
        Button {
          model.updateMacToken()
        } label: {
          HStack(spacing: 7) {
            if model.tokenSyncBusy { ProgressView().controlSize(.small) }
            Text("Update Mac token")
          }
          .font(OCPhone.body(13, weight: .medium))
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(OCPhone.accent)
        .disabled(model.tokenSyncBusy)

        Button(role: .destructive) {
          showClearToken = true
        } label: {
          Text("Clear token")
            .font(OCPhone.body(13, weight: .medium))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(OCPhone.danger)
        .disabled(model.tokenSyncBusy)
      }

      if let status = model.tokenSyncStatus {
        Text(status)
          .font(OCPhone.body(12, weight: .medium))
          .foregroundStyle(OCPhone.ok)
          .fixedSize(horizontal: false, vertical: true)
      }

      if let error = model.tokenSyncError {
        Text(error)
          .font(OCPhone.body(12))
          .foregroundStyle(OCPhone.danger)
          .fixedSize(horizontal: false, vertical: true)
      }

      Button {
        model.sendTestPush()
      } label: {
        HStack(spacing: 7) {
          if model.testPushBusy { ProgressView().controlSize(.small) }
          Text(model.testPushBusy ? "Sending…" : "Send test notification")
        }
        .font(OCPhone.body(13, weight: .medium))
      }
      .buttonStyle(.bordered)
      .tint(OCPhone.accent)
      .disabled(model.testPushBusy)

      if model.testPushSentAt != nil {
        Text("Sent to your Watch")
          .font(OCPhone.body(12, weight: .medium))
          .foregroundStyle(OCPhone.ok)
      }

      if let error = model.testPushError {
        Text(error)
          .font(OCPhone.body(12))
          .foregroundStyle(OCPhone.danger)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .phoneCard()
    .alert("Clear the Mac’s Watch token?", isPresented: $showClearToken) {
      Button("Cancel", role: .cancel) {}
      Button("Clear token", role: .destructive) { model.clearMacToken() }
    } message: {
      Text("Push notifications stop until you tap Update Mac token again.")
    }
  }

  private var refreshCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("REFRESH").font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.dim)
      Text("How often the Watch checks while a run is active. An idle Watch backs off to a minute, and Low Power Mode to two.")
        .font(OCPhone.body(13))
        .foregroundStyle(OCPhone.weak)
        .fixedSize(horizontal: false, vertical: true)
      Picker("Active refresh", selection: Binding(
        get: { model.cadence },
        set: { model.setCadence($0) }
      )) {
        ForEach(RefreshCadence.allCases) { cadence in
          Text(cadence.label).tag(cadence)
        }
      }
      .pickerStyle(.segmented)
    }
    .phoneCard()
  }

  private var appearanceCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("APPEARANCE").font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.dim)
        Spacer()
        if model.accentHex != AccentTheme.defaultHex {
          Button("Reset") { model.resetAccent() }
            .font(OCPhone.body(12, weight: .medium))
            .foregroundStyle(OCPhone.weak)
        }
      }
      Text("The accent used on both screens and the complication.")
        .font(OCPhone.body(13))
        .foregroundStyle(OCPhone.weak)
        .fixedSize(horizontal: false, vertical: true)

      HStack(spacing: 8) {
        ForEach(AccentTheme.presets, id: \.self) { hex in
          Button {
            model.setAccent(hex)
          } label: {
            Circle()
              .fill(Color(hex: hex))
              .frame(width: 26, height: 26)
              .overlay(
                Circle().strokeBorder(.white.opacity(model.accentHex == hex ? 0.9 : 0.1), lineWidth: 2)
              )
          }
          .buttonStyle(.plain)
        }
      }

      ColorPicker("Custom colour", selection: Binding(
        get: { AccentStore.shared.color },
        set: { model.setAccent(AccentTheme.hex(from: $0)) }
      ))
      .font(OCPhone.body(14, weight: .medium))
      .tint(OCPhone.accent)
    }
    .phoneCard()
  }

  private var watchLogCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("WATCH LOG").font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.dim)
        Spacer()
        Text("\(model.watchEvents.count)")
          .font(OCPhone.mono(10))
          .foregroundStyle(OCPhone.weak)
      }
      if let event = model.watchEvents.first(where: { $0.kind != "trace" }) {
        Text(event.message)
          .font(OCPhone.body(14, weight: .medium))
          .foregroundStyle(OCPhone.text)
          .fixedSize(horizontal: false, vertical: true)
        Text("\(event.kind) · \(event.date.formatted(date: .abbreviated, time: .shortened))")
          .font(OCPhone.mono(10, weight: .regular))
          .foregroundStyle(OCPhone.dim)
      } else {
        Text("No errors yet. Failed replies and approvals land here.")
          .font(OCPhone.body(13))
          .foregroundStyle(OCPhone.weak)
          .fixedSize(horizontal: false, vertical: true)
      }
      Button("View log") { showLog = true }
        .font(OCPhone.body(13, weight: .medium))
        .buttonStyle(.bordered)
        .tint(OCPhone.accent)
    }
    .phoneCard()
  }

  private var actions: some View {
    VStack(spacing: 10) {
      Button {
        showScan = true
      } label: {
        Label("Pair another server", systemImage: "qrcode.viewfinder")
          .font(OCPhone.body(15, weight: .medium))
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.bordered)
      .tint(OCPhone.accent)

      Button(role: .destructive) { model.unpair() } label: {
        Text("Unpair").font(OCPhone.body(15, weight: .medium)).frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderless)
      .foregroundStyle(OCPhone.danger)
    }
  }

  private var statusPill: some View {
    HStack(spacing: 5) {
      Circle().fill(pillColor).frame(width: 6, height: 6)
      Text(pillLabel).font(OCPhone.mono(10))
    }
    .foregroundStyle(pillColor)
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
    .background(Capsule().fill(pillColor.opacity(0.12)))
  }

  private var pillColor: Color {
    switch model.status {
    case .connected: OCPhone.ok
    case .failed: OCPhone.danger
    case .checking, .idle: OCPhone.weak
    }
  }

  private var pillLabel: String {
    switch model.status {
    case .connected: "CONNECTED"
    case .failed: "OFFLINE"
    case .checking: "CHECKING"
    case .idle: "NOT PAIRED"
    }
  }

  private var footer: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Works over your local network or an \(Text("opencode pair --remote").font(OCPhone.mono(11, weight: .regular))) tunnel. The watch talks to the server directly; this app only hands over the address and token.")
        .font(OCPhone.body(12))
        .foregroundStyle(OCPhone.dim)
        .fixedSize(horizontal: false, vertical: true)
      Text("OpenWatch \(AppBuild.display)")
        .font(OCPhone.mono(10, weight: .regular))
        .foregroundStyle(OCPhone.dim)
        .padding(.top, 4)
    }
  }

  private func stepRow(_ number: String, _ text: Text) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Text(number)
        .font(OCPhone.mono(12))
        .foregroundStyle(OCPhone.accent)
        .frame(width: 14, alignment: .leading)
      text
        .font(OCPhone.body(14))
        .foregroundStyle(OCPhone.weak)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
