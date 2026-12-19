import SwiftUI
import SwiftData
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Setup via Phone (Authenticated Local Pairing Screen)

struct PhoneQRSetupView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Bindable var settingsViewModel: SettingsViewModel
    let onSaved: () -> Void

    @State private var server = LocalConfigServer()
    @FocusState private var focusedControl: QRControl?

    private enum QRControl: Hashable {
        case approve
        case deny
        case newCode
        case done
    }

    private let ciContext = CIContext()

    var body: some View {
        ZStack {
            Color.auraBackground.ignoresSafeArea()

            HStack(spacing: 56) {
                // LEFT: QR Code Card + URL + On-TV Pairing Code
                VStack(spacing: 20) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 24)
                            .fill(Color.white)
                            .frame(width: 320, height: 320)

                        if let urlStr = server.setupURLString, let qrImage = generateQRCode(from: urlStr) {
                            Image(decorative: qrImage, scale: 1.0)
                                .interpolation(.none)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 274, height: 274)
                        } else {
                            ProgressView()
                                .scaleEffect(1.6)
                                .tint(.black)
                        }
                    }

                    if let pairingCode = server.pairingCodeDisplay {
                        VStack(spacing: 6) {
                            Text("PAIRING CODE")
                                .font(.system(size: 18, weight: .semibold))
                                .tracking(1.6)
                                .foregroundStyle(Color.auraSecondaryText)

                            Text(pairingCode)
                                .font(.system(size: 38, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.10), in: Capsule())
                        }
                    }

                    VStack(spacing: 6) {
                        Text(server.setupURLString ?? "Starting local endpoint...")
                            .font(.system(size: 20, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.88))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.06), in: Capsule())

                        HStack(spacing: 8) {
                            Circle()
                                .fill(server.isLockedOut ? Color.red : (server.isRunning ? Color.green : Color.orange))
                                .frame(width: 9, height: 9)
                            Text(server.lastSavedSummary ?? server.statusMessage)
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(server.savedSubmissionsCount > 0 ? Color.green : Color.auraSecondaryText)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                        }
                    }
                }
                .frame(width: 430)

                // RIGHT: Instructions, Explicit TV Authorization Prompt & Controls
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Phone Local Tools (QR Pairing)", systemImage: "qrcode.viewfinder")
                            .font(.system(size: 42, weight: .bold))
                            .foregroundStyle(.white)

                        Text("Scan to upload custom subtitle fonts or transfer credential-free preference backups. Sessions expire after 5 minutes and close immediately when you leave this screen. Enter API keys and manifest URLs directly in AuraTV Settings using Apple TV's encrypted iPhone keyboard.")
                            .font(.system(size: 20))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineSpacing(4)
                    }

                    if let pending = server.pendingApproval {
                        VStack(alignment: .leading, spacing: 14) {
                            Label("Approval Required: \(pending.action.displayTitle)", systemImage: "checkmark.shield")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(.white)

                            Text(pending.detail)
                                .font(.system(size: 18))
                                .foregroundStyle(.white.opacity(0.8))

                            GlassEffectContainer(spacing: 16) {
                                HStack(spacing: 16) {
                                    Button {
                                        server.approvePendingAction(id: pending.id)
                                        focusedControl = .done
                                    } label: {
                                        Text("Approve Once (60s)")
                                            .font(AuraTypography.actionLabel)
                                            .padding(.horizontal, 20)
                                            .frame(minHeight: 34)
                                    }
                                    .buttonStyle(.glassProminent)
                                    .buttonBorderShape(.capsule)
                                    .controlSize(.small)
                                    .focused($focusedControl, equals: .approve)

                                    Button(role: .destructive) {
                                        server.denyPendingAction()
                                        focusedControl = .done
                                    } label: {
                                        Text("Deny")
                                            .font(AuraTypography.actionLabel)
                                            .padding(.horizontal, 20)
                                            .frame(minHeight: 34)
                                    }
                                    .buttonStyle(.glass)
                                    .buttonBorderShape(.capsule)
                                    .controlSize(.small)
                                    .focused($focusedControl, equals: .deny)
                                }
                            }
                        }
                        .padding(22)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18)
                                .stroke(Color.white.opacity(0.16), lineWidth: 1)
                        )
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            statusRow(
                                title: "AIOStreams / Stremio",
                                value: settingsViewModel.aioStreamsUrl.isEmpty ? "Configure in Settings" : "Configured",
                                isConfigured: !settingsViewModel.aioStreamsUrl.isEmpty
                            )
                            statusRow(
                                title: "TMDB API Key",
                                value: settingsViewModel.tmdbApiKey.isEmpty ? "Configure in Settings" : "Stored in Keychain",
                                isConfigured: !settingsViewModel.tmdbApiKey.isEmpty
                            )
                            statusRow(
                                title: "MDBList Ratings",
                                value: settingsViewModel.mdblistApiKey.isEmpty ? "Optional" : "Stored in Keychain",
                                isConfigured: !settingsViewModel.mdblistApiKey.isEmpty
                            )
                            statusRow(
                                title: "OMDb Episode IMDb",
                                value: settingsViewModel.omdbApiKey.isEmpty ? "Optional" : "Stored in Keychain",
                                isConfigured: !settingsViewModel.omdbApiKey.isEmpty
                            )
                            statusRow(
                                title: "AI Translation (\(settingsViewModel.aiTranslationProvider))",
                                value: settingsViewModel.aiTranslationApiKey.isEmpty ? "Optional" : "Stored in Keychain",
                                isConfigured: !settingsViewModel.aiTranslationApiKey.isEmpty
                            )
                        }
                    }

                    if let err = server.errorMessage {
                        Text(err)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.orange)
                    }

                    GlassEffectContainer(spacing: 16) {
                        HStack(spacing: 16) {
                            Button {
                                server.rotatePairingCode()
                            } label: {
                                Text("New Pairing Code")
                                    .font(AuraTypography.actionLabel)
                                    .padding(.horizontal, 22)
                                    .frame(minHeight: 34)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                            .focused($focusedControl, equals: .newCode)

                            Button {
                                server.stop()
                                dismiss()
                            } label: {
                                Text("Done")
                                    .font(AuraTypography.actionLabel)
                                    .padding(.horizontal, 24)
                                    .frame(minHeight: 34)
                            }
                            .buttonStyle(.glassProminent)
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                            .focused($focusedControl, equals: .done)
                        }
                    }
                }
                .frame(maxWidth: 700, alignment: .leading)
            }
            .padding(64)
        }
        .defaultFocus($focusedControl, .done)
        .onChange(of: server.pendingApproval?.id) { _, newValue in
            if newValue != nil {
                focusedControl = .approve
            }
        }
        .onAppear {
            server.start(context: modelContext) {
                settingsViewModel.loadSettings(context: modelContext)
                onSaved()
            }
            focusedControl = .done
        }
        .onDisappear {
            server.stop()
        }
    }

    @ViewBuilder
    private func statusRow(title: String, value: String, isConfigured: Bool) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
            Spacer()
            HStack(spacing: 8) {
                Image(systemName: isConfigured ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(isConfigured ? Color.green : Color.white.opacity(0.45))
                Text(value)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isConfigured ? Color.white : Color.white.opacity(0.55))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func generateQRCode(from text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let outputImage = filter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        return ciContext.createCGImage(scaled, from: scaled.extent)
    }
}
