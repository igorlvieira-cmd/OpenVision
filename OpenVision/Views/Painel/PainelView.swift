// OpenVision - PainelView.swift
// Read-only bridge panel. Polls while the tab is visible and never posts.

import SwiftUI

@MainActor
final class PainelModel: ObservableObject {
    @Published private(set) var phase: PainelPhase = .loading
    @Published var perguntaAberta: PainelPergunta?

    private let settings: SettingsManager
    private let fetch: (String, String) async -> PainelFetchResult

    init(settings: SettingsManager = .shared, fetch: @escaping (String, String) async -> PainelFetchResult = { base, key in
        await PainelService.fetch(baseURL: base, apiKey: key)
    }) {
        self.settings = settings
        self.fetch = fetch
    }

    func reload() async {
        let settings = settings.settings
        let result = await fetch(settings.openAIBaseURL, settings.openAIAPIKey)
        phase = PainelPhase(result)
    }
}

enum PainelPhase: Equatable {
    case loading
    case loaded(PainelSnapshot)
    case disabled
    case unauthorized
    case unavailable(String)

    init(_ result: PainelFetchResult) {
        switch result {
        case .loaded(let snapshot): self = .loaded(snapshot)
        case .disabled: self = .disabled
        case .unauthorized: self = .unauthorized
        case .unavailable(let message): self = .unavailable(message)
        }
    }
}

struct PainelView: View {
    @StateObject private var model = PainelModel()
    @ObservedObject private var wakeLog = WakeWordReactivationLog.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Group {
                switch model.phase {
                case .loading:
                    ProgressView("Carregando o painel…")
                        .tint(Theme.accent)
                case .disabled:
                    status("Painel desligado na ponte", systemImage: "power")
                case .unauthorized:
                    status("Erro de token da ponte", systemImage: "key.slash")
                case .unavailable(let message):
                    status(message.isEmpty ? "Não foi possível carregar o painel" : message, systemImage: "wifi.exclamationmark")
                case .loaded(let snapshot):
                    conteudo(snapshot)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg)
            .navigationTitle("Painel")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                Text(wakeLog.debugLine)
                    .font(.caption2)
                    .foregroundColor(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.vertical, 6)
                    .background(Theme.bg)
            }
            .refreshable { await model.reload() }
        }
        .task {
            await model.reload()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                if Task.isCancelled { break }
                await model.reload()
            }
        }
        .sheet(item: $model.perguntaAberta) { pergunta in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(pergunta.curta.isEmpty ? "Pergunta sem texto" : pergunta.curta)
                            .font(.body)
                            .foregroundColor(Theme.textPrimary)
                        ForEach(Array(pergunta.opcoes.enumerated()), id: \.offset) { _, opcao in
                            Text(opcao)
                                .font(.subheadline)
                                .foregroundColor(Theme.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                }
                .background(Theme.bg)
                .navigationTitle("Pergunta")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fechar") { model.perguntaAberta = nil }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func status(_ text: String, systemImage: String) -> some View {
        ContentUnavailableView(text, systemImage: systemImage)
            .foregroundColor(Theme.textSecondary)
    }

    private func conteudo(_ snapshot: PainelSnapshot) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                fabrica(snapshot.fabrica)
                contextos(snapshot.contextos)
                perguntas(snapshot.perguntas)
                filas(snapshot.filas)
                mensagens(titulo: "Últimas mensagens Muse", itens: snapshot.chats.muse)
                mensagens(titulo: "Últimas mensagens Técnico", itens: snapshot.chats.tecnico)
            }
            .padding()
        }
    }

    private func fabrica(_ fabrica: PainelFabrica) -> some View {
        secao("Fábrica", frescor: PainelFreshness.label(seconds: fabrica.idadeS)) {
            rotulo("Motor", valor: fabrica.resumo.motor.isEmpty ? "—" : fabrica.resumo.motor)
                .foregroundColor(fabrica.resumo.motor == "ligado" ? Theme.accent : Theme.textPrimary)
            rotulo("Fila do dono", valor: PainelFormat.count(fabrica.resumo.filaDoDono))
            rotulo("Gasto", valor: PainelFormat.usdPerHour(fabrica.resumo.gastoUsdH))
            rotulo("Teto", valor: PainelFormat.usdPerHour(fabrica.resumo.tetoUsdH))
            VStack(alignment: .leading, spacing: 4) {
                Text("Diretores de pé")
                    .font(.caption)
                    .foregroundColor(Theme.textSecondary)
                Text(fabrica.resumo.diretoresDePe.isEmpty ? "—" : fabrica.resumo.diretoresDePe)
                    .font(.subheadline)
                    .foregroundColor(Theme.textPrimary)
            }
            if fabrica.resumo.demandasAbertas.isEmpty {
                Text("Nenhuma demanda aberta")
                    .font(.subheadline)
                    .foregroundColor(Theme.textSecondary)
            } else {
                ForEach(fabrica.resumo.demandasAbertas) { demanda in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(demanda.produto.isEmpty ? demanda.chave : demanda.produto)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(Theme.textPrimary)
                        ProgressView(value: demanda.fraction)
                            .tint(Theme.accent)
                        Text("\(PainelFormat.count(demanda.aprovados)) de \(PainelFormat.count(demanda.total)) aprovados")
                            .font(.caption)
                            .foregroundColor(Theme.textSecondary)
                    }
                }
            }
            if !fabrica.resumo.ocorrencias.isEmpty {
                Text("Ocorrências")
                    .font(.caption)
                    .foregroundColor(Theme.textSecondary)
                ForEach(Array(fabrica.resumo.ocorrencias.enumerated()), id: \.offset) { _, item in
                    Text(item)
                        .font(.subheadline)
                        .foregroundColor(Theme.textPrimary)
                }
            }
        }
    }

    private func contextos(_ contextos: PainelContextos) -> some View {
        secao("Contextos", frescor: nil) {
            rotulo("Muse", valor: PainelFreshness.label(seconds: contextos.muse))
            rotulo("Grok", valor: PainelFreshness.label(seconds: contextos.grok))
            rotulo("Painel", valor: PainelFreshness.label(seconds: contextos.painel))
        }
    }

    private func perguntas(_ itens: [PainelPergunta]) -> some View {
        secao("Perguntas abertas", frescor: nil) {
            if itens.isEmpty {
                Text("Nenhuma pergunta aberta")
                    .font(.subheadline)
                    .foregroundColor(Theme.textSecondary)
            }
            ForEach(itens) { pergunta in
                VStack(alignment: .leading, spacing: 8) {
                    Text(pergunta.curta.isEmpty ? "Pergunta sem texto" : pergunta.curta)
                        .font(.subheadline)
                        .foregroundColor(Theme.textPrimary)
                    ForEach(Array(pergunta.opcoes.enumerated()), id: \.offset) { _, opcao in
                        Button(opcao.isEmpty ? "Opção" : opcao) {
                            abrir(pergunta)
                        }
                        .buttonStyle(.bordered)
                        .tint(Theme.accent)
                    }
                }
            }
        }
    }

    private func abrir(_ pergunta: PainelPergunta) {
        let trimmed = pergunta.link.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, let url = URL(string: trimmed) {
            openURL(url)
        } else {
            model.perguntaAberta = pergunta
        }
    }

    private func filas(_ filas: PainelFilas) -> some View {
        secao("Filas", frescor: nil) {
            rotulo("Muse esperando", valor: PainelFormat.count(filas.museEsperando))
            rotulo("Grok esperando", valor: PainelFormat.count(filas.grokEsperando))
            rotulo("Avisos por falar", valor: PainelFormat.count(filas.avisosPorFalar))
            ForEach(filas.itens) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.destino.isEmpty ? "Fila" : item.destino)
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                    Text(item.texto.isEmpty ? "—" : item.texto)
                        .font(.subheadline)
                        .foregroundColor(Theme.textPrimary)
                }
            }
        }
    }

    private func mensagens(titulo: String, itens: [PainelChatMessage]) -> some View {
        secao(titulo, frescor: nil) {
            if itens.isEmpty {
                Text("Nenhuma mensagem")
                    .font(.subheadline)
                    .foregroundColor(Theme.textSecondary)
            }
            ForEach(Array(itens.enumerated()), id: \.offset) { _, mensagem in
                VStack(alignment: .leading, spacing: 2) {
                    Text(mensagem.de.isEmpty ? mensagem.tipo : mensagem.de)
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                    Text(mensagem.texto.isEmpty ? "—" : mensagem.texto)
                        .font(.subheadline)
                        .foregroundColor(Theme.textPrimary)
                }
            }
        }
    }

    private func secao<Content: View>(_ titulo: String, frescor: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(titulo)
                    .font(.headline)
                    .foregroundColor(Theme.heading)
                Spacer()
                if let frescor {
                    Text(frescor)
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.bgElevated)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    private func rotulo(_ titulo: String, valor: String) -> some View {
        HStack {
            Text(titulo)
                .foregroundColor(Theme.textSecondary)
            Spacer()
            Text(valor)
                .foregroundColor(Theme.textPrimary)
        }
        .font(.subheadline)
    }
}
