import ImageIO
import SwiftUI
import UIKit

struct SessionDetailView: View {
  let sessionID: String
  let fallback: SessionSnapshot
  @Bindable var model: WatchModel
  @State private var showReply = false
  @State private var answers: [String: String] = [:]

  private var snapshot: SessionSnapshot {
    model.snapshots.first { $0.id == sessionID } ?? fallback
  }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
      VStack(alignment: .leading, spacing: 11) {
        header
        if model.phase == .offline, let last = model.lastUpdated {
          HStack(spacing: 4) {
            Image(systemName: "wifi.slash").font(.system(size: 9))
            Text("Offline · last known \(RelativeTime.short(last))").font(OC.meta(9))
          }
          .foregroundStyle(OC.danger)
        }
        if let error = model.errorText, model.phase != .offline {
          Text(error)
            .font(OC.meta(10))
            .foregroundStyle(OC.danger)
            .fixedSize(horizontal: false, vertical: true)
        }
        if !visiblePermissions.isEmpty || !visibleForms.isEmpty {
          requests
        }
        if let userPreview = snapshot.userPreview, !userPreview.isEmpty {
          messageCard("YOU", userPreview)
        }
        if let preview = snapshot.preview, !preview.isEmpty {
          messageCard("AGENT", preview)
        } else if visiblePermissions.isEmpty && visibleForms.isEmpty && snapshot.userPreview == nil {
          Text("Waiting for the first message.")
            .font(OC.body(12))
            .foregroundStyle(OC.weak)
            .ocCard()
        }
        actions
      }
      .padding(.horizontal, 2)
      .padding(.bottom, 54)
    }
    .onAppear {
      #if DEBUG
      // Promo capture: nudge the question card up so its submit row is whole.
      if Demo.screen == "form" || Demo.screen == "multi" {
        Task {
          try? await Task.sleep(for: .milliseconds(2500))
          withAnimation(nil) {
            proxy.scrollTo("submit", anchor: UnitPoint(x: 0.5, y: 0.97))
          }
        }
      }
      #endif
    }
    .background(OC.canvas)
    .navigationTitle("")
    .navigationBarTitleDisplayMode(.inline)
      .refreshable { await model.refresh(force: true) }
      .task { await model.loadPreview(for: sessionID) }
    .onAppear {
      #if DEBUG
      if Demo.screen == "reply" || Demo.screen == "sketch" || Demo.screen == "attach" {
        showReply = true
      }
      #endif
    }
    .onAppear {
      #if DEBUG
      // Promo recording: a real, smooth scroll from the header to the submit.
      if Demo.screen == "session",
         ProcessInfo.processInfo.environment["OC_DEMO_SCROLL"] != nil {
        // Recording: let the permission land, then reveal the agent's reason.
        Task {
          try? await Task.sleep(for: .milliseconds(1600))
          withAnimation(.easeInOut(duration: 1.2)) {
            proxy.scrollTo("agent", anchor: .bottom)
          }
        }
      }
      if Demo.screen == "multi",
         ProcessInfo.processInfo.environment["OC_DEMO_SCROLL"] != nil {
        Task {
          try? await Task.sleep(for: .milliseconds(1200))
          withAnimation(.easeInOut(duration: 2.2)) {
            proxy.scrollTo("submit", anchor: .bottom)
          }
        }
      }
      #endif
    }
    }
    .sheet(isPresented: $showReply) {
      ReplySheet(model: model, snapshot: snapshot)
        .buttonBorderShape(.roundedRectangle(radius: OC.corner))
    }
  }

  private var actions: some View {
    VStack(spacing: 7) {
      // anchor for the capture scroll
      Button { showReply = true } label: {
        HStack(spacing: 5) {
          Image(systemName: "mic.fill").font(.system(size: 12))
          Text("Reply").font(OC.meta(12))
        }
      }
      .buttonStyle(OCOutlineButtonStyle(tint: OC.accent, verticalPadding: 24))

      if snapshot.state == .working {
        Button { Task { await model.stop(snapshot.session) } } label: {
          HStack(spacing: 5) {
            Image(systemName: "stop.fill").font(.system(size: 11))
            Text("Stop").font(OC.meta(12))
          }
        }
        .buttonStyle(OCOutlineButtonStyle(tint: OC.danger))
      }
    }
    .id("actions")
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(snapshot.title)
        .font(OC.title(15))
        .foregroundStyle(OC.text)
        .fixedSize(horizontal: false, vertical: true)

      HStack(spacing: 5) {
        StatusDot(state: snapshot.state, size: 6)
        Text(snapshot.state.label)
          .font(OC.meta(10))
          .foregroundStyle(snapshot.needsYou ? OC.accent : OC.weak)
        Text("·").foregroundStyle(OC.dim)
        Text(RelativeTime.short(snapshot.session.lastActivity))
          .font(OC.meta(10))
          .foregroundStyle(OC.dim)
        if let agent = snapshot.session.agent {
          Text("·").foregroundStyle(OC.dim)
          Text(agent).font(OC.meta(10)).foregroundStyle(OC.dim)
        }
        Spacer(minLength: 0)
      }
    }
  }

  /// A request is hidden the moment it is submitted and comes straight back if
  /// the call throws: `actionInFlight` is cleared in the model's defer, so a
  /// failure re-renders the same card with its error.
  private var visiblePermissions: [PermissionRequest] {
    snapshot.permissions.filter { model.actionInFlight != $0.id }
  }

  private var visibleForms: [FormRequest] {
    snapshot.forms.filter { model.actionInFlight != $0.id }
  }

  private var requests: some View {
    VStack(alignment: .leading, spacing: 9) {
      ForEach(visiblePermissions) { permission in
        PermissionCard(model: model, permission: permission, directory: snapshot.session.directory)
      }
      ForEach(visibleForms) { form in
        FormCard(model: model, form: form, directory: snapshot.session.directory)
      }
    }
  }

  private func messageCard(_ label: String, _ text: String) -> some View {
    MessageCard(label: label, text: text)
      .id(label == "YOU" ? "you" : "agent")
  }
}

// MARK: - Message

/// A long agent message is clipped to eight lines. Tapping the card opens it
/// in full; tapping again folds it back, so the request cards below stay close.
struct MessageCard: View {
  let label: String
  let text: String
  @State private var expanded = false

  /// Eight lines on a 46mm watch is roughly this much text.
  private var isLong: Bool { text.count > 200 }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 4) {
        Text(label)
          .font(OC.meta(9))
          .tracking(1.3)
          .foregroundStyle(label == "YOU" ? OC.weak : OC.dim)
        Spacer(minLength: 0)
        if isLong {
          Text(expanded ? "LESS" : "MORE")
            .font(OC.meta(8))
            .tracking(1.1)
            .foregroundStyle(OC.accent)
        }
      }
      Text(text)
        .font(OC.body(12))
        .foregroundStyle(OC.text.opacity(0.92))
        .lineSpacing(1.5)
        .lineLimit(expanded ? nil : 8)
        .fixedSize(horizontal: false, vertical: true)
    }
    .ocCard()
    .contentShape(Rectangle())
    .onTapGesture {
      guard isLong else { return }
      withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
    }
    .accessibilityElement(children: .combine)
    .accessibilityHint(isLong ? (expanded ? "Double tap to collapse" : "Double tap to read the whole message") : "")
  }
}

// MARK: - Requests

/// What an "always" approval persists. `save` is the server's list of glob
/// patterns, one per resource it would stop asking about; real payloads repeat
/// the same pattern, so identical strings collapse and first-seen order stays.
enum AlwaysAllow {
  /// A 46mm screen holds this many patterns at a glance.
  static let visibleLimit = 8

  static func patterns(for permission: PermissionRequest) -> [String] {
    var seen = Set<String>()
    return (permission.save ?? [])
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }
}

struct PermissionCard: View {
  @Bindable var model: WatchModel
  let permission: PermissionRequest
  let directory: String
  @State private var expanded = false
  @State private var showAlways = false

  private var working: Bool { model.actionInFlight == permission.id }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 5) {
        Image(systemName: "hand.raised.fill").font(.system(size: 10))
        Text("PERMISSION").font(OC.meta(9)).tracking(1.2)
        Spacer(minLength: 0)
      }
      .foregroundStyle(OC.accent)

      Text(permission.action)
        .font(OC.title(14))
        .foregroundStyle(OC.text)
        .lineLimit(2)

      if let resources = permission.resources, !resources.isEmpty {
        Text(resources.prefix(2).joined(separator: "\n"))
          .font(OC.meta(10))
          .foregroundStyle(OC.weak)
          .lineLimit(expanded ? 8 : 2)
      }

      if let failure = model.lastFailure, failure.id == permission.id {
        Text(failure.message)
          .font(OC.meta(10))
          .foregroundStyle(OC.danger)
          .fixedSize(horizontal: false, vertical: true)
      }

      if working {
        HStack(spacing: 5) {
          ProgressView().controlSize(.mini)
          Text("Sending…").font(OC.meta(10)).foregroundStyle(OC.weak)
        }
      } else {
        Button("Allow once") {
          Task { await model.reply(to: permission, decision: "once") }
        }
        .buttonStyle(OCOutlineButtonStyle(tint: OC.accent))

        HStack(spacing: 6) {
          // Always is scoped to the patterns the server would stop asking
          // about, so it confirms them before writing the rule.
          Button("Always") { showAlways = true }
            .buttonStyle(OCOutlineButtonStyle(tint: OC.accent.opacity(0.8), verticalPadding: 6))
          Button("Reject") {
            Task { await model.reply(to: permission, decision: "reject") }
          }
          .buttonStyle(OCOutlineButtonStyle(tint: OC.danger.opacity(0.85), verticalPadding: 6))
        }
        .font(OC.meta(11))
      }
    }
    .ocCard()
    .sheet(isPresented: $showAlways) {
      AlwaysAllowSheet(model: model, permission: permission)
        .buttonBorderShape(.roundedRectangle(radius: OC.corner))
    }
    .onAppear {
      #if DEBUG
      // Promo capture: "Always" needs a tap, so open its confirmation directly.
      if Demo.screen == "session",
         ProcessInfo.processInfo.environment["OC_DEMO_ALWAYS"] == "1" {
        Task {
          try? await Task.sleep(for: .milliseconds(900))
          showAlways = true
        }
      }
      #endif
    }
  }
}

/// The confirmation behind "Always": the patterns this approval will persist,
/// then one button that sends the same `always` reply the card used to send.
struct AlwaysAllowSheet: View {
  @Bindable var model: WatchModel
  let permission: PermissionRequest
  @Environment(\.dismiss) private var dismiss
  @State private var sending = false

  private var patterns: [String] { AlwaysAllow.patterns(for: permission) }
  private var shown: [String] { Array(patterns.prefix(AlwaysAllow.visibleLimit)) }
  private var hidden: Int { max(0, patterns.count - shown.count) }

  var body: some View {
    // No inner ScrollView: a watch sheet gives a scroll view no height, and
    // seven short rows plus the buttons fit a 46mm screen at a glance.
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 5) {
        Image(systemName: "checkmark.shield.fill").font(.system(size: 10))
        Text("ALWAYS ALLOW").font(OC.meta(9)).tracking(1.2)
        Spacer(minLength: 0)
      }
      .foregroundStyle(OC.accent)

      Text(permission.action)
        .font(OC.title(13))
        .foregroundStyle(OC.text)
        .lineLimit(1)

      if patterns.isEmpty {
        // Nothing was offered to save — say what the one-off approval covers.
        Text(permission.summary)
          .font(OC.meta(10))
          .foregroundStyle(OC.weak)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        Text(patterns.count == 1 ? "Stops asking for:" : "Stops asking for \(patterns.count) patterns:")
          .font(OC.meta(9))
          .foregroundStyle(OC.weak)

        VStack(alignment: .leading, spacing: 0) {
          ForEach(shown, id: \.self) { pattern in
            HStack(alignment: .firstTextBaseline, spacing: 4) {
              Image(systemName: "checkmark")
                .font(.system(size: 8))
                .foregroundStyle(OC.accent)
              Text(pattern)
                .font(OC.meta(10))
                .foregroundStyle(OC.text)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
            .accessibilityElement(children: .combine)
          }
          if hidden > 0 {
            Text("+\(hidden) more")
              .font(OC.meta(9))
              .foregroundStyle(OC.weak)
          }
        }
      }

      if let failure = model.lastFailure, failure.id == permission.id {
        Text(failure.message)
          .font(OC.meta(10))
          .foregroundStyle(OC.danger)
          .fixedSize(horizontal: false, vertical: true)
      }

      Spacer(minLength: 2)

      HStack(spacing: 5) {
        Button {
          guard !sending else { return }
          sending = true
          dismiss()
          Task { await model.reply(to: permission, decision: "always") }
        } label: {
          Text("Allow always").font(OC.meta(11)).frame(maxWidth: .infinity)
        }
        .buttonStyle(OCOutlineButtonStyle(tint: OC.accent, verticalPadding: 6))
        .disabled(sending)

        Button("Cancel") { dismiss() }
          .buttonStyle(OCOutlineButtonStyle(tint: OC.text.opacity(0.6), verticalPadding: 6))
          .font(OC.meta(11))
          .disabled(sending)
      }
      .controlSize(.small)
      .padding(.top, 2)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .padding(.horizontal, 2)
    // Clear the sheet's close button in the top-left corner.
    .padding(.top, 12)
    .background(OC.canvas)
  }
}

struct FormCard: View {
  @Bindable var model: WatchModel
  let form: FormRequest
  let directory: String
  @State private var answers: [String: String] = [:]
  @State private var multi: [String: Set<String>] = [:]

  private var fields: [FormField] { form.fields ?? [] }
  private var working: Bool { model.actionInFlight == form.id }

  /// One string field with options is a single-answer question: tapping an
  /// option answers it. Everything else (multiselect, boolean, free text,
  /// several fields) collects answers and submits once.
  private var singleChoice: FormField? {
    guard fields.count == 1,
          fields[0].type == "string",
          let options = fields[0].choiceOptions, !options.isEmpty else { return nil }
    return fields[0]
  }

  private var question: String {
    if fields.count == 1, let field = fields.first { return questionText(field) }
    return form.title
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 5) {
        Image(systemName: "questionmark.bubble.fill").font(.system(size: 10))
        Text("QUESTION").font(OC.meta(9)).tracking(1.2)
        Spacer(minLength: 0)
      }
      .foregroundStyle(OC.accent)

      Text(question)
        .font(OC.title(13))
        .foregroundStyle(OC.text)
        .fixedSize(horizontal: false, vertical: true)

      if let field = singleChoice, let options = field.choiceOptions {
        ForEach(options.prefix(5)) { option in
          Button {
            submit(field: field, value: option.value)
          } label: {
            HStack(alignment: .top, spacing: 5) {
              Image(systemName: "circle")
                .font(.system(size: 10))
                .foregroundStyle(OC.dim)
              VStack(alignment: .leading, spacing: 1) {
                Text(option.label).font(OC.meta(12))
                if let description = option.description, !description.isEmpty {
                  Text(description).font(OC.body(10)).foregroundStyle(OC.weak).lineLimit(1)
                }
              }
              Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .disabled(working)
        }
      } else {
        ForEach(fields.prefix(4)) { field in
          fieldView(field)
        }
        Button {
          submitAll()
        } label: {
          HStack(spacing: 5) {
            if working { ProgressView().controlSize(.mini) }
            Text(working ? "Sending…" : "Submit")
          }
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(OCOutlineButtonStyle(tint: OC.accent))
        .disabled(working || !isComplete)
        .id("submit")
      }

      if let failure = model.lastFailure, failure.id == form.id {
        Text(failure.message)
          .font(OC.meta(10))
          .foregroundStyle(OC.danger)
          .fixedSize(horizontal: false, vertical: true)
      }

      if working && singleChoice != nil {
        HStack(spacing: 5) {
          ProgressView().controlSize(.mini)
          Text("Sending…").font(OC.meta(10)).foregroundStyle(OC.weak)
        }
      }
    }
    .ocCard()
    .onAppear {
      #if DEBUG
      // Promo capture: show the multi-select filling in.
      if Demo.screen == "multi",
         ProcessInfo.processInfo.environment["OC_DEMO_CHECKS"] == "animate",
         let field = fields.first(where: { $0.type == "multiselect" }),
         let options = field.choiceOptions {
        let values = options.prefix(2).map(\.value)
        Task {
          for (index, value) in values.enumerated() {
            try? await Task.sleep(for: .milliseconds(index == 0 ? 1400 : 700))
            multi[field.key, default: []].insert(value)
          }
        }
      } else if Demo.screen == "multi",
         let raw = ProcessInfo.processInfo.environment["OC_DEMO_CHECKS"],
         let count = Int(raw), count > 0,
         let field = fields.first(where: { $0.type == "multiselect" }),
         let options = field.choiceOptions {
        multi[field.key] = Set(options.prefix(count).map(\.value))
      }
      #endif
    }
  }

  @ViewBuilder
  private func fieldView(_ field: FormField) -> some View {
    if field.type == "multiselect", let options = field.choiceOptions {
      VStack(alignment: .leading, spacing: 4) {
        fieldHeading(field)
        ForEach(options.prefix(5)) { option in
          Button {
            toggle(field.key, option.value)
          } label: {
            optionLabel(option, checkmark: true, selected: isSelected(field.key, option.value))
          }
          .buttonStyle(.plain)
          .foregroundStyle(isSelected(field.key, option.value) ? OC.accent : OC.text)
          .disabled(working)
        }
      }
    } else if let options = field.choiceOptions {
      VStack(alignment: .leading, spacing: 4) {
        fieldHeading(field)
        ForEach(options.prefix(5)) { option in
          Button {
            answers[field.key] = option.value
          } label: {
            HStack(spacing: 4) {
              Image(systemName: answers[field.key] == option.value ? "largecircle.fill.circle" : "circle")
                .font(.system(size: 9))
              Text(option.label).font(OC.meta(11)).lineLimit(1)
              Spacer(minLength: 0)
            }
          }
          .buttonStyle(.plain)
          .foregroundStyle(answers[field.key] == option.value ? OC.accent : OC.text)
          .disabled(working)
        }
      }
    } else if field.type == "boolean" {
      VStack(alignment: .leading, spacing: 4) {
        fieldHeading(field)
        HStack(spacing: 6) {
          Button("Yes") { answers[field.key] = "true" }
            .buttonStyle(OCOutlineButtonStyle(
              tint: answers[field.key] == "true" ? OC.accent : OC.text.opacity(0.45),
              verticalPadding: 5
            ))
          Button("No") { answers[field.key] = "false" }
            .buttonStyle(OCOutlineButtonStyle(
              tint: answers[field.key] == "false" ? OC.accent : OC.text.opacity(0.45),
              verticalPadding: 5
            ))
        }
        .font(OC.meta(11))
      }
    } else {
      TextFieldLink(prompt: Text(field.title ?? "Your answer"), label: {
        VStack(alignment: .leading, spacing: 1) {
          Text((field.title ?? field.key).uppercased()).font(OC.meta(9)).foregroundStyle(OC.dim)
          Text(answers[field.key] ?? "Tap to answer")
            .font(OC.meta(11))
            .foregroundStyle(answers[field.key] == nil ? OC.dim : OC.text)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }, onSubmit: { answers[field.key] = $0 })
    }
  }

  @ViewBuilder
  private func fieldHeading(_ field: FormField) -> some View {
    if let title = field.title, !title.isEmpty {
      Text(title).font(OC.meta(10)).foregroundStyle(OC.weak)
    }
  }

  private func optionLabel(_ option: FormOption, checkmark: Bool, selected: Bool = false) -> some View {
    HStack(alignment: .top, spacing: 5) {
      if checkmark {
        Image(systemName: selected ? "checkmark.square.fill" : "square")
          .font(.system(size: 10))
      }
      VStack(alignment: .leading, spacing: 1) {
        Text(option.label).font(OC.meta(12))
        if let description = option.description, !description.isEmpty {
          Text(description).font(OC.body(10)).foregroundStyle(OC.weak).lineLimit(1)
        }
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func isSelected(_ key: String, _ value: String) -> Bool {
    (multi[key] ?? []).contains(value)
  }

  private func toggle(_ key: String, _ value: String) {
    var set = multi[key] ?? []
    if set.contains(value) { set.remove(value) } else { set.insert(value) }
    multi[key] = set
  }

  /// The question tool puts the actual question in the field's description and
  /// a generic "Questions" title on the form.
  private func questionText(_ field: FormField) -> String {
    if let description = field.description, !description.isEmpty { return description }
    if let title = field.title, !title.isEmpty { return title }
    return form.title
  }

  private var isComplete: Bool {
    fields.allSatisfy { field in
      guard field.required == true || fields.count == 1 else { return true }
      if field.type == "multiselect" { return !(multi[field.key] ?? []).isEmpty }
      return answers[field.key] != nil
    }
  }

  private func submit(field: FormField, value: String) {
    guard !working else { return }
    Task { await model.answer(form: form, answers: [field.key: .string(value)], directory: directory) }
  }

  private func submitAll() {
    guard !working else { return }
    var payload: [String: FormAnswer] = [:]
    for field in fields {
      if field.type == "multiselect" {
        let values = Array(multi[field.key] ?? [])
        if !values.isEmpty { payload[field.key] = .strings(values) }
      } else if field.type == "boolean" {
        if let answer = answers[field.key] { payload[field.key] = .boolean(answer == "true") }
      } else if let answer = answers[field.key] {
        payload[field.key] = .string(answer)
      }
    }
    Task { await model.answer(form: form, answers: payload, directory: directory) }
  }
}

// MARK: - Reply

struct ReplySheet: View {
  @Bindable var model: WatchModel
  let snapshot: SessionSnapshot
  @Environment(\.dismiss) private var dismiss
  @State private var sending = false
  @State private var error: String?
  @State private var attachment: OpenCodeAPI.PromptAttachment?
  @State private var drawing = false

  private let quick: [String] = ["Continue", "Looks good", "Try again"]

  var body: some View {
    Group {
      if drawing {
        // A full screen cover presented from inside a sheet tears the stack
        // down on watchOS, so the pad replaces the reply list in place.
        SketchPad(
          onUse: { data in
            attachment = OpenCodeAPI.PromptAttachment(data: data)
            drawing = false
          },
          onCancel: { drawing = false }
        )
      } else {
        replyList
      }
    }
    .background(OC.canvas)
  }

  private var replyList: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 8) {
          Text("Reply to \(snapshot.title)")
            .font(OC.meta(10))
            .foregroundStyle(OC.weak)
            .lineLimit(2)

          TextFieldLink(prompt: Text("Say something"), label: {
            HStack(spacing: 5) {
              Image(systemName: "mic.fill").font(.system(size: 11))
              Text("Dictate a reply").font(OC.meta(11))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
          }, onSubmit: { send($0) })
          .buttonStyle(OCOutlineButtonStyle(tint: OC.accent, verticalPadding: 6))
          .id("dictate")

          ForEach(quick, id: \.self) { text in
            Button(text) { send(text) }
              .buttonStyle(OCOutlineButtonStyle(tint: OC.text.opacity(0.7)))
              .font(OC.meta(11))
              .disabled(sending)
          }

          attachRow

          if sending {
            HStack(spacing: 5) {
              ProgressView().controlSize(.mini)
              Text(attachment == nil ? "Sending…" : "Sending image…")
                .font(OC.meta(10)).foregroundStyle(OC.weak)
            }
          }
          if let error {
            Text(error).font(OC.meta(10)).foregroundStyle(OC.danger)
          }
        }
        .padding(.horizontal, 2)
      }
      .onAppear {
        #if DEBUG
        // Promo capture: bring the dictation row into frame.
        if Demo.screen == "reply" {
          let animated = ProcessInfo.processInfo.environment["OC_DEMO_SCROLL"] != nil
          Task {
            try? await Task.sleep(for: .milliseconds(animated ? 1200 : 350))
            withAnimation(animated ? .easeInOut(duration: 1.3) : nil) {
              proxy.scrollTo("dictate", anchor: .center)
            }
          }
        }
        // Capture the two attach states without touching a server.
        if Demo.screen == "attach", attachment == nil {
          attachment = SketchPad.previewAttachment()
          Task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(nil) { proxy.scrollTo("attached", anchor: .bottom) }
          }
        }
        if Demo.screen == "sketch" { drawing = true }
        #endif
      }
    }
  }

  /// The Watch has no camera and no photo library, so a doodle is the one
  /// image it can make on its own. It travels as a PNG in the prompt.
  @ViewBuilder private var attachRow: some View {
    Button {
      drawing = true
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "scribble").font(.system(size: 11))
        Text(attachment == nil ? "Draw an image" : "Redraw").font(OC.meta(11))
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 2)
    }
    .buttonStyle(OCOutlineButtonStyle(tint: OC.text.opacity(0.7), verticalPadding: 5))
    .disabled(sending)
    .id("attach")

    if let attachment, let image = UIImage(data: attachment.data) {
      HStack(spacing: 7) {
        Image(uiImage: image)
          .resizable()
          .scaledToFill()
          .frame(width: 36, height: 36)
          .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        VStack(alignment: .leading, spacing: 1) {
          Text("Sketch").font(OC.meta(10)).foregroundStyle(OC.text)
          Text(SketchPad.sizeLabel(attachment.data.count))
            .font(OC.meta(9)).foregroundStyle(OC.weak)
        }
        Spacer(minLength: 0)
        Button {
          self.attachment = nil
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(.system(size: 13))
            .foregroundStyle(OC.dim)
        }
        .buttonStyle(.plain)
        .disabled(sending)
      }
      .ocCard()
      .id("attached")
    }
  }

  private func send(_ text: String) {
    guard !sending else { return }
    let image = attachment
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || image != nil else { return }
    sending = true
    error = nil
    Task {
      let ok = await model.send(text, attachment: image, to: snapshot.session)
      sending = false
      if ok { dismiss() } else { error = model.errorText ?? "Couldn’t send that message" }
    }
  }
}

/// A finger-drawn sketch, rasterised to PNG. The Watch offers no photo picker
/// (`PHPickerViewController` and `UIImagePickerController` are
/// `API_UNAVAILABLE(watchos)`) and no PencilKit, so this is the only image a
/// watch can produce by itself.
struct SketchPad: View {
  var onUse: (Data) -> Void
  var onCancel: () -> Void
  @State private var strokes: [SketchStroke] = []
  @State private var live: [CGPoint] = []
  @State private var canvas: CGSize = .zero
  @State private var failed = false

  var body: some View {
    VStack(spacing: 7) {
      HStack(spacing: 4) {
        Button {
          onCancel()
        } label: {
          Image(systemName: "xmark")
            .font(.system(size: 11, weight: .semibold))
            .frame(width: 28, height: 24)
        }
        .buttonStyle(.plain)
        .foregroundStyle(OC.weak)

        Spacer(minLength: 0)
        Text("Sketch").font(OC.meta(10)).foregroundStyle(OC.weak)
        Spacer(minLength: 0)

        Button {
          strokes.removeAll()
          live = []
        } label: {
          Image(systemName: "arrow.uturn.backward")
            .font(.system(size: 11, weight: .semibold))
            .frame(width: 28, height: 24)
        }
        .buttonStyle(.plain)
        .foregroundStyle(strokes.isEmpty ? OC.dim : OC.weak)
        .disabled(strokes.isEmpty)
      }

      GeometryReader { geometry in
        ZStack {
          Canvas { context, size in
            for stroke in strokes { stroke.draw(in: context, size: size) }
            if !live.isEmpty { SketchStroke(points: live).draw(in: context, size: size) }
          }
          .contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0)
              .onChanged { value in
                guard canvas.width > 1, canvas.height > 1 else { return }
                // Normalised, so the sketch survives a layout change.
                live.append(CGPoint(
                  x: min(max(value.location.x / canvas.width, 0), 1),
                  y: min(max(value.location.y / canvas.height, 0), 1)
                ))
              }
              .onEnded { _ in
                if !live.isEmpty { strokes.append(SketchStroke(points: live)) }
                live = []
                failed = false
              }
          )

          if strokes.isEmpty && live.isEmpty {
            Text("Draw with your finger")
              .font(OC.meta(10))
              .foregroundStyle(OC.dim)
              .allowsHitTesting(false)
          }
        }
        .background(OC.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(OC.border, lineWidth: 1)
        )
        // Geometry is zero at first appearance, so size arrives as it lays out.
        .onChange(of: geometry.size, initial: true) { _, size in
          canvas = size
          #if DEBUG
          if Demo.screen == "sketch", strokes.isEmpty {
            strokes = SketchPad.sampleStrokes()
          }
          #endif
        }
      }

      Button {
        use()
      } label: {
        Text(strokes.isEmpty ? "Draw something first" : "Use image")
          .font(OC.meta(11))
      }
      .buttonStyle(OCCapsuleButtonStyle(
        fill: strokes.isEmpty ? OC.surfaceHigh : OC.accent,
        text: strokes.isEmpty ? OC.dim : .black,
        verticalPadding: 7
      ))
      .disabled(strokes.isEmpty)

      if failed {
        Text("Couldn’t make the image").font(OC.meta(9)).foregroundStyle(OC.danger)
      }
    }
    .padding(.horizontal, 2)
    .padding(.bottom, 2)
    .background(OC.canvas)
  }

  private func use() {
    guard let data = SketchPad.png(from: strokes, size: canvas) else {
      failed = true
      return
    }
    onUse(data)
  }

  static func sizeLabel(_ bytes: Int) -> String {
    bytes < 1024 ? "\(bytes) B" : "\(Int((Double(bytes) / 1024).rounded())) KB"
  }

  /// Paints the same strokes the screen shows into a PNG. WatchOS has no
  /// UIGraphicsImageRenderer, so this is a plain bitmap context encoded by
  /// ImageIO. 2× keeps the ink crisp when the agent or the transcript scales
  /// it up.
  static func png(from strokes: [SketchStroke], size: CGSize) -> Data? {
    guard size.width > 1, size.height > 1, !strokes.isEmpty else { return nil }
    let scale: CGFloat = 2
    let pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    guard let context = CGContext(
      data: nil,
      width: Int(pixels.width),
      height: Int(pixels.height),
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    context.scaleBy(x: scale, y: scale)
    // CGContext starts bottom-left; strokes arrive in view coordinates.
    context.translateBy(x: 0, y: size.height)
    context.scaleBy(x: 1, y: -1)
    context.setFillColor(CGColor(red: 0.113, green: 0.113, blue: 0.113, alpha: 1))
    context.fill(CGRect(origin: .zero, size: size))
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.setLineWidth(3)
    for stroke in strokes {
      guard let first = stroke.points.first else { continue }
      if stroke.points.count == 1 {
        let centre = stroke.point(first, in: size)
        context.fillEllipse(in: CGRect(x: centre.x - 1.5, y: centre.y - 1.5, width: 3, height: 3))
        continue
      }
      let path = CGMutablePath()
      path.move(to: stroke.point(first, in: size))
      for point in stroke.points.dropFirst() { path.addLine(to: stroke.point(point, in: size)) }
      context.addPath(path)
      context.strokePath()
    }
    guard let image = context.makeImage() else { return nil }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return data as Data
  }

  #if DEBUG
  static func previewAttachment() -> OpenCodeAPI.PromptAttachment? {
    let size = CGSize(width: 160, height: 150)
    guard let data = png(from: sampleStrokes(), size: size) else { return nil }
    return OpenCodeAPI.PromptAttachment(data: data)
  }

  /// A small doodle for captures: a wave inside a box, with an arrow under it.
  static func sampleStrokes() -> [SketchStroke] {
    var wave: [CGPoint] = []
    for index in 0...48 {
      let t = Double(index) / 48
      wave.append(CGPoint(x: 0.16 + 0.68 * t, y: 0.40 + 0.10 * sin(t * .pi * 3)))
    }
    let box = [
      CGPoint(x: 0.22, y: 0.26),
      CGPoint(x: 0.78, y: 0.26),
      CGPoint(x: 0.78, y: 0.60),
      CGPoint(x: 0.22, y: 0.60),
      CGPoint(x: 0.22, y: 0.26),
    ]
    var arrow: [CGPoint] = []
    for index in 0...20 {
      let t = Double(index) / 20
      arrow.append(CGPoint(x: 0.34 + 0.32 * t, y: 0.82 - 0.04 * t))
    }
    arrow.append(CGPoint(x: 0.60, y: 0.72))
    arrow.append(CGPoint(x: 0.66, y: 0.78))
    return [SketchStroke(points: wave), SketchStroke(points: box), SketchStroke(points: arrow)]
  }
  #endif
}

/// Points are normalised to 0…1 of the pad, so a sketch keeps its shape when
/// the canvas is laid out again.
struct SketchStroke: Identifiable, Equatable {
  let id = UUID()
  var points: [CGPoint]

  func point(_ point: CGPoint, in size: CGSize) -> CGPoint {
    CGPoint(x: point.x * size.width, y: point.y * size.height)
  }

  func path(in size: CGSize) -> Path {
    var path = Path()
    guard let first = points.first else { return path }
    if points.count == 1 {
      let centre = point(first, in: size)
      path.addEllipse(in: CGRect(x: centre.x - 1.5, y: centre.y - 1.5, width: 3, height: 3))
      return path
    }
    path.move(to: point(first, in: size))
    for point in points.dropFirst() { path.addLine(to: self.point(point, in: size)) }
    return path
  }

  func draw(in context: GraphicsContext, size: CGSize) {
    context.stroke(
      path(in: size),
      with: .color(.white),
      style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
    )
  }
}