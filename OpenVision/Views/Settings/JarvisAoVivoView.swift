// OpenVision - JarvisAoVivoView.swift
// Transcrição, tarefas delegadas e cartões que o Jarvis manda durante a conversa.

import SwiftUI

struct JarvisAoVivoView: View {
    @ObservedObject private var store = JarvisSessionStore.shared

    var body: some View {
        List {
            if store.lines.isEmpty && store.tasks.isEmpty && store.cards.isEmpty {
                Text("A conversa aparece aqui quando o Jarvis estiver falando.")
                    .foregroundStyle(.secondary)
            }
            if !store.cards.isEmpty {
                Section("Cartões") {
                    ForEach(store.cards) { card in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(cardTitle(card.kind)).font(.caption).foregroundStyle(.secondary)
                            Text(card.summary)
                        }
                    }
                }
            }
            if !store.tasks.isEmpty {
                Section("Tarefas") {
                    ForEach(store.tasks) { task in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(task.destino) · \(taskStatus(task.status))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(task.tarefa)
                            if !task.resultado.isEmpty {
                                Text(task.resultado).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if !store.lines.isEmpty {
                Section("Conversa") {
                    ForEach(store.lines) { line in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.papel == "usuario" ? "Igor" : "Jarvis")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(line.texto)
                        }
                    }
                }
            }
        }
        .navigationTitle("Ao vivo")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func cardTitle(_ kind: String) -> String {
        switch kind {
        case "weather": return "Clima"
        case "finance": return "Mercado"
        case "sports": return "Jogo"
        case "flight": return "Voo"
        case "fabrica": return "Fábrica"
        case "system": return "Sistema"
        default: return "Cartão"
        }
    }

    private func taskStatus(_ status: String) -> String {
        switch status {
        case "aceita": return "aceita"
        case "pendente": return "em andamento"
        case "concluida": return "pronta"
        case "erro": return "falhou"
        default: return status
        }
    }
}

struct JarvisCardBanner: View {
    let summary: String

    var body: some View {
        Text(summary)
            .font(.caption)
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.55)))
            .padding(.horizontal)
    }
}
