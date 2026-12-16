// OpenVision - JarvisSettingsView.swift
// Liga o Jarvis dos óculos. A ponte atual continua sendo o padrão enquanto isto está desligado.

import SwiftUI

struct JarvisSettingsView: View {
    @EnvironmentObject var settingsManager: SettingsManager
    @Environment(\.dismiss) private var dismiss

    @State private var enabled = false
    @State private var baseURL = ""
    @State private var token = ""
    @State private var vision = false

    var body: some View {
        Form {
            Section {
                Toggle("Usar o Jarvis nos óculos", isOn: $enabled)
            } footer: {
                Text("Desligado, a conversa continua na ponte de sempre. Ligado, a voz vai para o endereço do Jarvis.")
            }

            Section {
                TextField("https://oculos.exemplo.com", text: $baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                SecureField("Token", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Servidor")
            } footer: {
                Text("O endereço não leva /v1 no fim. O app abre /realtime sozinho.")
            }

            Section {
                Toggle("Enviar a câmera quando eu pedir para olhar", isOn: $vision)
            } footer: {
                Text(JarvisVision.costNote)
            }

            Section {
                NavigationLink {
                    JarvisAoVivoView()
                } label: {
                    Label("Conversa e tarefas", systemImage: "text.bubble")
                }
            }
        }
        .navigationTitle("Jarvis")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            enabled = settingsManager.settings.jarvisEnabled
            baseURL = settingsManager.settings.jarvisBaseURL
            token = settingsManager.settings.jarvisToken
            vision = settingsManager.settings.jarvisVisionEnabled
        }
        .onDisappear { save() }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Salvar") { save(); dismiss() }
            }
        }
    }

    private func save() {
        settingsManager.settings.jarvisEnabled = enabled
        settingsManager.settings.jarvisBaseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        settingsManager.settings.jarvisToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        settingsManager.settings.jarvisVisionEnabled = vision
    }
}
