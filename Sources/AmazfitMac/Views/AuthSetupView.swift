import SwiftUI

struct AuthSetupView: View {
    @EnvironmentObject private var bluetooth: BluetoothManager
    @EnvironmentObject private var healthStore: HealthStore
    @State private var keyInput: String = ""
    @State private var feedbackMessage: String?
    @State private var feedbackIsError: Bool = false

    private var liveValidation: AuthKeyValidationResult {
        KeychainService.validate(rawInput: keyInput)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Auth Key & Zepp OS Services")
                            .font(.title2.weight(.bold))
                        Text("ECDH-B163 + AES-128-ECB encrypted session management stored securely in macOS Keychain")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusPill(
                        text: bluetooth.zeppAuthState.rawValue,
                        color: authColor,
                        icon: bluetooth.zeppAuthState == .authenticated ? "lock.open.fill" : "lock.fill"
                    )
                }

                // Key & Handshake card
                DashboardCard(tint: authColor) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Image(systemName: bluetooth.zeppAuthState == .authenticated ? "checkmark.seal.fill" : "key.fill")
                                .font(.title2)
                                .foregroundStyle(authColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bluetooth.authKeyLoaded ? "Key Stored in Keychain (\(bluetooth.authKeyPreview ?? ""))" : "No Auth Key Configured")
                                    .font(.headline)
                                Text(bluetooth.zeppAuthError ?? (bluetooth.zeppAuthState == .authenticated ? "Encrypted Zepp OS V2 session active — all supported endpoints unlocked." : "Automatically authenticates when connected to your Amazfit watch."))
                                    .font(.caption)
                                    .foregroundStyle(bluetooth.zeppAuthError != nil ? .red : .secondary)
                            }
                            Spacer()
                            if bluetooth.connectionState == .connected && bluetooth.authKeyLoaded {
                                Button("Re-Authenticate") {
                                    bluetooth.startZeppAuthentication()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                            if bluetooth.authKeyLoaded {
                                Button("Remove Key", role: .destructive) {
                                    bluetooth.deleteAuthKey()
                                    feedbackMessage = "Key removed from Keychain."
                                    feedbackIsError = false
                                }
                                .controlSize(.small)
                            }
                        }

                        Divider()

                        HStack(spacing: 10) {
                            SecureField("Replace 32-char hex auth key…", text: $keyInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .monospaced))
                            Button("Save to Keychain") {
                                switch bluetooth.saveAuthKey(keyInput) {
                                case .success:
                                    keyInput = ""
                                    feedbackMessage = "Saved valid key to macOS Keychain."
                                    feedbackIsError = false
                                case .failure(let err):
                                    feedbackMessage = err.localizedDescription
                                    feedbackIsError = true
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!liveValidation.isValid)

                            Button("Import File") {
                                switch bluetooth.importAuthKeyFromFile() {
                                case .success:
                                    feedbackMessage = "Imported from ~/.config/amazfit-mac/auth_key."
                                    feedbackIsError = false
                                case .failure(let err):
                                    feedbackMessage = err.localizedDescription
                                    feedbackIsError = true
                                }
                            }
                        }

                        if let msg = feedbackMessage {
                            Text(msg).font(.caption.weight(.medium)).foregroundStyle(feedbackIsError ? .red : .green)
                        }
                    }
                }

                // Discovered Zepp OS Endpoints
                DashboardCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Discovered Zepp OS Endpoints (0x0000)", systemImage: "cpu.fill")
                                .font(.headline)
                            Spacer()
                            Text("\(healthStore.archive.supportedEndpoints.count) endpoint(s)")
                                .font(.caption).foregroundStyle(.secondary)
                        }

                        if healthStore.archive.supportedEndpoints.isEmpty {
                            Text("Authenticate with your watch to list every Zepp OS service endpoint it supports.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 10)], spacing: 10) {
                                ForEach(healthStore.archive.supportedEndpoints) { ep in
                                    HStack {
                                        Text(ep.hexCode)
                                            .font(.system(.caption, design: .monospaced).weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                        Text(ep.name)
                                            .font(.caption)
                                            .lineLimit(1)
                                        Spacer()
                                        if ep.encrypted {
                                            Image(systemName: "lock.fill")
                                                .font(.caption2)
                                                .foregroundStyle(.green)
                                        }
                                    }
                                    .padding(8)
                                    .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private var authColor: Color {
        switch bluetooth.zeppAuthState {
        case .authenticated: return .green
        case .authenticating: return .blue
        case .failed: return .red
        case .idle: return bluetooth.authKeyLoaded ? .blue : .orange
        }
    }
}
