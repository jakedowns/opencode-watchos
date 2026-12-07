import AVFoundation
import SwiftUI

struct PastePairingView: View {
  @Bindable var model: PhoneModel
  @Environment(\.dismiss) private var dismiss
  @State private var text = ""
  @State private var working = false
  @State private var error: String?

  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 16) {
        Text("Paste the pairing link or its JSON.")
          .font(.system(size: 14))
          .foregroundStyle(OCPhone.weak)
        TextEditor(text: $text)
          .font(OCPhone.mono(13, weight: .regular))
          .scrollContentBackground(.hidden)
          .padding(10)
          .frame(minHeight: 150)
          .background(RoundedRectangle(cornerRadius: 14).fill(OCPhone.card))
          .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.08)))
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()

        if let error {
          Text(error).font(.system(size: 13)).foregroundStyle(OCPhone.danger)
        }

        Button {
          if let target = PairingLink.parse(text) {
            working = true
            error = nil
            Task {
              await model.pair(target)
              working = false
              if let pairingError = model.pairingError { error = pairingError }
              else { dismiss() }
            }
          } else {
            error = "That doesn’t look like a pairing link. Copy the link \(Text("opencode pair").font(OCPhone.mono(12))) printed."
          }
        } label: {
          HStack(spacing: 8) {
            if working { ProgressView().tint(.black) }
            Text(working ? "Pairing…" : "Pair")
          }
          .font(.system(size: 16, weight: .semibold))
          .frame(maxWidth: .infinity)
          .padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .tint(OCPhone.accent)
        .foregroundStyle(.black)
        .disabled(working || text.isEmpty)

        Spacer()
      }
      .padding(20)
      .background(OCPhone.canvas)
      .navigationTitle("Paste link")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
    }
  }
}

struct ManualPairingView: View {
  @Bindable var model: PhoneModel
  @Environment(\.dismiss) private var dismiss
  @State private var url = "http://"
  @State private var username = "opencode"
  @State private var token = ""
  @State private var working = false
  @State private var error: String?

  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 14) {
        field("Server URL", text: $url, placeholder: "http://192.168.1.20:4096")
        field("Username", text: $username, placeholder: "opencode")
        field("Token", text: $token, placeholder: "from opencode pair")
        if let error {
          Text(error).font(.system(size: 13)).foregroundStyle(OCPhone.danger)
        }
        Button {
          working = true
          error = nil
          Task {
            error = await model.saveManual(url: url, username: username, token: token)
            working = false
            if error == nil { dismiss() }
          }
        } label: {
          HStack(spacing: 8) {
            if working { ProgressView().tint(.black) }
            Text(working ? "Connecting…" : "Connect")
          }
          .font(.system(size: 16, weight: .semibold))
          .frame(maxWidth: .infinity)
          .padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .tint(OCPhone.accent)
        .foregroundStyle(.black)
        .disabled(working || url.isEmpty || token.isEmpty)
        Spacer()
      }
      .padding(20)
      .background(OCPhone.canvas)
      .navigationTitle("Manual setup")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
    }
  }

  private func field(_ title: String, text: Binding<String>, placeholder: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title.uppercased()).font(OCPhone.mono(10)).tracking(1.2).foregroundStyle(OCPhone.dim)
      TextField(placeholder, text: text)
        .font(OCPhone.mono(14, weight: .regular))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .keyboardType(title == "Server URL" ? .URL : .default)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(OCPhone.card))
    }
  }
}

struct ScanPairingView: View {
  @Bindable var model: PhoneModel
  @Environment(\.dismiss) private var dismiss
  @State private var scanned = false
  @State private var error: String?
  @State private var available = QRCamera.isAvailable

  var body: some View {
    content
      .task {
        guard available else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
          available = await AVCaptureDevice.requestAccess(for: .video)
        case .denied, .restricted:
          available = false
        default:
          break
        }
      }
  }

  @ViewBuilder
  private var content: some View {
    ZStack {
      OCPhone.canvas.ignoresSafeArea()
      if available {
        QRCameraView { code in
          guard !scanned else { return }
          scanned = true
          guard let target = PairingLink.parse(code) else {
            error = "That QR code isn’t an OpenCode pairing code."
            scanned = false
            return
          }
          Task {
            await model.pair(target)
            if let pairingError = model.pairingError {
              error = pairingError
              scanned = false
            } else {
              dismiss()
            }
          }
        }
        .ignoresSafeArea()
        .overlay(alignment: .center) {
          RoundedRectangle(cornerRadius: 26)
            .strokeBorder(OCPhone.accent, style: StrokeStyle(lineWidth: 3, dash: [10, 8]))
            .frame(width: 240, height: 240)
        }
        .overlay(alignment: .bottom) {
          VStack(spacing: 10) {
            if let error {
              Text(error)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(OCPhone.danger)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            }
            Text("Point at the QR code \(Text("opencode pair").font(OCPhone.mono(12))) printed.")
              .font(.system(size: 13))
              .foregroundStyle(OCPhone.weak)
              .multilineTextAlignment(.center)
              .padding(.horizontal, 24)
          }
          .padding(.bottom, 40)
        }
      } else {
        VStack(spacing: 14) {
          Image(systemName: "camera.fill").font(.system(size: 34)).foregroundStyle(OCPhone.dim)
          Text("Camera unavailable").font(.system(size: 17, weight: .semibold)).foregroundStyle(OCPhone.text)
          Text("Use Paste pairing link instead, or run this on a device.")
            .font(.system(size: 14)).foregroundStyle(OCPhone.weak).multilineTextAlignment(.center)
          Button("Close") { dismiss() }
            .buttonStyle(.bordered)
            .tint(OCPhone.accent)
        }
        .padding(30)
      }
    }
    .overlay(alignment: .topTrailing) {
      Button { dismiss() } label: {
        Image(systemName: "xmark")
          .font(.system(size: 13, weight: .bold))
          .padding(10)
          .background(Circle().fill(.black.opacity(0.55)))
          .foregroundStyle(.white)
      }
      .padding(18)
    }
  }
}
