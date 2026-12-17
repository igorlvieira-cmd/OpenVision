// OpenVision - GlassesSettingsView.swift
// Meta Ray-Ban glasses registration and status

import SwiftUI
import MWDATCore

struct GlassesSettingsView: View {
    // MARK: - Environment

    @EnvironmentObject var glassesManager: GlassesManager
    @ObservedObject private var voice = VoiceCommandService.shared
    @ObservedObject private var metrics = MetricsCollector.shared
    @ObservedObject private var wakeLog = WakeWordReactivationLog.shared

    // MARK: - State

    @State private var isRegistering: Bool = false
    @State private var errorMessage: String?
    @State private var showingUnregisterConfirmation: Bool = false

    // MARK: - Body

    var body: some View {
        Form {
            Section {
                Text(BuildStamp.label)
                    .font(.caption)
                Text(glassesManager.inputDiagnostics)
                    .font(.caption2)
                Text(voice.wakePulse)
                    .font(.caption2)
                Text(wakeLog.debugLine)
                    .font(.caption2)
                Text(metrics.latencyLine)
                    .font(.caption2)
                Text(JarvisVision.costNote)
                    .font(.caption2)
            } header: {
                Text("Diagnóstico")
            }

            Section {
                if glassesManager.inputRecords.isEmpty {
                    Text("Nenhum evento ainda.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(Array(glassesManager.inputRecords.reversed())) { record in
                        Text("\(record.source) · \(record.type) · \(Self.hora(record.at))")
                            .font(.caption2)
                            .accessibilityLabel(
                                "\(record.source), \(record.type), \(Self.hora(record.at))"
                            )
                    }
                }
            } header: {
                Text("Eventos dos óculos")
            } footer: {
                Text("Até 50 eventos. Mostra o que chegou, para medir no aparelho.")
            }

            // Registration Section
            Section {
                if glassesManager.isRegistered {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text("Registered")
                            .foregroundColor(.green)
                        Spacer()
                        Button("Unregister") {
                            showingUnregisterConfirmation = true
                        }
                        .foregroundColor(.red)
                        .font(.caption)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Register with Meta AI app to access your glasses")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        Button {
                            register()
                        } label: {
                            HStack {
                                Spacer()
                                if isRegistering {
                                    ProgressView()
                                        .padding(.trailing, 8)
                                    Text("Opening Meta AI...")
                                } else {
                                    Image(systemName: "person.badge.plus")
                                    Text("Register App")
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isRegistering)
                    }
                }

                if let error = errorMessage {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
            } header: {
                Text("Registration")
            } footer: {
                Text("Registration opens the Meta AI app where you'll grant OpenVision access to your glasses.")
            }

            // Device Status Section
            if glassesManager.isRegistered {
                Section {
                    HStack {
                        Text("Connected Devices")
                        Spacer()
                        Text("\(glassesManager.connectedDeviceCount)")
                            .foregroundColor(.secondary)
                    }

                    if let device = glassesManager.connectedDevice {
                        HStack {
                            Text("Active Device")
                            Spacer()
                            Text(device)
                                .foregroundColor(.secondary)
                        }
                    }

                    HStack {
                        Text("Streaming")
                        Spacer()
                        if glassesManager.isStreaming {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(.red)
                                    .frame(width: 8, height: 8)
                                Text("Active")
                                    .foregroundColor(.red)
                            }
                        } else {
                            Text("Inactive")
                                .foregroundColor(.secondary)
                        }
                    }
                } header: {
                    Text("Device Status")
                }

                // Camera Controls
                Section {
                    Button {
                        Task {
                            await glassesManager.startStreaming()
                        }
                    } label: {
                        Label("Start Camera Stream", systemImage: "video")
                    }
                    .disabled(glassesManager.isStreaming)

                    // Stages/updates the on-glasses developer component (DWA) via Meta AI.
                    // Sessions die with "Device unavailable"/"Session ended by device" when the
                    // DWA is missing ("DWA did not report its version" in the SDK log) — this is
                    // the SDK's recovery path for that state.
                    Button {
                        Task {
                            do {
                                try await Wearables.shared.openDATGlassesAppUpdate()
                            } catch {
                                glassesManager.errorMessage = "Glasses app update hand-off failed: \(error.localizedDescription)"
                            }
                        }
                    } label: {
                        Label("Install/Update Glasses App", systemImage: "arrow.down.circle")
                    }

                    Button {
                        Task {
                            await glassesManager.stopStreaming()
                        }
                    } label: {
                        Label("Stop Camera Stream", systemImage: "video.slash")
                    }
                    .disabled(!glassesManager.isStreaming)

                    Button {
                        Task {
                            await glassesManager.capturePhoto()
                        }
                    } label: {
                        Label("Capture Photo", systemImage: "camera")
                    }
                    .disabled(glassesManager.connectedDevice == nil)

                    HStack {
                        Text("Buttons")
                        Spacer()
                        Text(glassesManager.areButtonsActive ? "Active" : "Waiting")
                            .foregroundColor(glassesManager.areButtonsActive ? .green : .secondary)
                    }
                    Text(glassesManager.inputDiagnostics)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                } header: {
                    Text("Camera Controls")
                } footer: {
                    Text(Self.botoesNota)
                }
            }

            // Help Section
            Section {
                Link(destination: URL(string: "https://developer.meta.com/docs/wearables")!) {
                    HStack {
                        Text("Meta Wearables Documentation")
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                            .foregroundColor(.secondary)
                    }
                }

                NavigationLink {
                    TroubleshootingView()
                } label: {
                    Text("Troubleshooting")
                }
            } header: {
                Text("Help")
            }
        }
        .navigationTitle("Glasses")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Unregister Glasses",
            isPresented: $showingUnregisterConfirmation,
            titleVisibility: .visible
        ) {
            Button("Unregister", role: .destructive) {
                Task {
                    await glassesManager.unregister()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will disconnect your glasses from OpenVision. You'll need to re-register to use them again.")
        }
        .alert("Error", isPresented: .constant(glassesManager.errorMessage != nil)) {
            Button("OK") {
                glassesManager.errorMessage = nil
            }
        } message: {
            if let error = glassesManager.errorMessage {
                Text(error)
            }
        }
    }

    private static let botoesNota = """
    O app não impede o que o sistema faz: o touchpad segue na música e o botão de \
    captura pode tirar a foto do sistema. Com o Jarvis ligado, o toque curto do botão \
    de captura e o toque duplo no touchpad abrem ou fecham a conversa, quando o evento \
    chega. Segurar o botão de captura tira a foto.
    """

    private static func hora(_ date: Date) -> String {
        horaFormato.string(from: date)
    }

    private static let horaFormato: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "pt_BR")
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    // MARK: - Methods

    private func register() {
        isRegistering = true
        errorMessage = nil

        Task {
            do {
                try await glassesManager.register()
                await MainActor.run {
                    isRegistering = false
                }
            } catch {
                await MainActor.run {
                    isRegistering = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Troubleshooting View

struct TroubleshootingView: View {
    var body: some View {
        List {
            Section("Registration Issues") {
                TroubleshootingItem(
                    title: "Meta AI app not opening",
                    solution: "Make sure Meta AI app is installed and you're signed in."
                )
                TroubleshootingItem(
                    title: "Registration fails",
                    solution: "Enable Developer Mode in Meta AI app settings, then try again."
                )
                TroubleshootingItem(
                    title: "App not appearing in Meta AI",
                    solution: "Check that your Meta App ID is correctly configured."
                )
            }

            Section("Connection Issues") {
                TroubleshootingItem(
                    title: "No devices found",
                    solution: "Ensure your glasses are paired with your iPhone via Bluetooth."
                )
                TroubleshootingItem(
                    title: "Streaming not starting",
                    solution: "Close other apps that might be using the glasses camera."
                )
                TroubleshootingItem(
                    title: "Poor video quality",
                    solution: "Make sure you have good lighting and stable Bluetooth connection."
                )
            }
        }
        .navigationTitle("Troubleshooting")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TroubleshootingItem: View {
    let title: String
    let solution: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.medium)
            Text(solution)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    NavigationStack {
        GlassesSettingsView()
            .environmentObject(GlassesManager.shared)
    }
}
