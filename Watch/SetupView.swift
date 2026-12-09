import SwiftUI

struct SetupView: View {
  @Bindable var model: WatchModel
  @State private var showManual = false

  var body: some View {
    ScrollView {
      VStack(spacing: 12) {
        ZStack {
          Circle().fill(OC.accent.opacity(0.16)).frame(width: 54, height: 54)
          Text(">_")
            .font(.system(size: 19, weight: .heavy, design: .monospaced))
            .foregroundStyle(OC.accent)
        }
        .padding(.top, 4)

        Text("OpenWatch")
          .font(OC.title(18))
          .foregroundStyle(OC.text)

        Text("Pair on your iPhone")
          .font(OC.body(13))
          .foregroundStyle(OC.weak)

        VStack(alignment: .leading, spacing: 6) {
          step("1", Text("Run \(Text("opencode pair").font(OC.meta(10)).foregroundStyle(OC.accent)) on your Mac."))
          step("2", Text("Open the iPhone companion app and scan the QR code."))
          step("3", Text("Keep both apps open until the watch shows your sessions."))
        }
        .ocCard()

        VStack(spacing: 6) {
          Button("Sync from iPhone") { WatchConfigReceiver.shared.requestFromPhone() }
            .font(OC.meta(11))
            .buttonStyle(.borderedProminent)
            .tint(OC.accent)
            .foregroundStyle(.black)
          Button("Set up manually") { showManual = true }
            .font(OC.meta(11))
            .buttonStyle(.bordered)
            .tint(OC.accent)
        }
      }
      .padding(.horizontal, 4)
      .padding(.bottom, 8)
    }
    .background(OC.canvas)
    .sheet(isPresented: $showManual) {
      ManualSetupView(model: model)
    }
  }

  private func step(_ number: String, _ text: Text) -> some View {
    HStack(alignment: .top, spacing: 7) {
      Text(number)
        .font(OC.meta(10))
        .foregroundStyle(OC.accent)
        .frame(width: 12, alignment: .leading)
      text
        .font(OC.body(11))
        .foregroundStyle(OC.weak)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct ManualSetupView: View {
  @Bindable var model: WatchModel
  @Environment(\.dismiss) private var dismiss
  @State private var url = ""
  @State private var username = "opencode"
  @State private var token = ""
  @State private var connecting = false
  @State private var error: String?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 9) {
        Text("Connect directly")
          .font(OC.title(14))
        Text("The URL your Mac shows for OpenCode, and the token from \(Text("opencode pair").font(OC.meta(10)).foregroundStyle(OC.accent)).")
          .font(OC.body(11))
          .foregroundStyle(OC.weak)
          .fixedSize(horizontal: false, vertical: true)

        TextFieldRow(title: "Server URL", placeholder: "http://192.168.1.20:4096", value: $url)
        TextFieldRow(title: "Username", placeholder: "opencode", value: $username)
        TextFieldRow(title: "Token", placeholder: "password", value: $token)

        if let error {
          Text(error).font(OC.meta(10)).foregroundStyle(OC.danger)
        }

        Button {
          Task {
            connecting = true
            error = await model.saveManual(url: url, username: username, token: token)
            connecting = false
            if error == nil { dismiss() }
          }
        } label: {
          HStack(spacing: 5) {
            if connecting { ProgressView().controlSize(.mini) }
            Text(connecting ? "Connecting…" : "Connect")
          }
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(OC.accent)
        .disabled(connecting || url.isEmpty || token.isEmpty)
      }
      .padding(.horizontal, 2)
    }
    .background(OC.canvas)
  }
}

struct TextFieldRow: View {
  let title: String
  let placeholder: String
  @Binding var value: String

  var body: some View {
    TextFieldLink(prompt: Text(placeholder), label: {
      VStack(alignment: .leading, spacing: 1) {
        Text(title.uppercased()).font(OC.meta(9)).foregroundStyle(OC.dim)
        Text(value.isEmpty ? placeholder : value)
          .font(OC.meta(11))
          .foregroundStyle(value.isEmpty ? OC.dim : OC.text)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .ocCard()
    }, onSubmit: { value = $0 })
  }
}
