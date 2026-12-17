// OpenVision - PainelView.swift
// Read-only bridge panel. Four tabs, a fixed "needs you" bar, poll while visible.

import SwiftUI

private enum PainelCor {
    static let ambar = Color(red: 0.98, green: 0.76, blue: 0.32)
    static let alerta = Color(red: 1.0, green: 0.38, blue: 0.35)
}

@MainActor
final class PainelModel: ObservableObject {
    @Published private(set) var phase: PainelPhase = .loading

    private let settings: SettingsManager
    private let fetch: (String, String) async -> PainelFetchResult

    init(
        settings: SettingsManager = .shared,
        fetch: @escaping (String, String) async -> PainelFetchResult = { base, key in
            await PainelService.fetch(baseURL: base, apiKey: key)
        }
    ) {
        self.settings = settings
        self.fetch = fetch
    }

    init(preview phase: PainelPhase) {
        self.settings = .shared
        self.fetch = { _, _ in
            if case .loaded(let quadro) = phase { return .loaded(quadro) }
            return .unavailable("Sem exemplo")
        }
        self.phase = phase
    }

    func reload() async {
        let settings = settings.settings
        let result = await fetch(settings.openAIBaseURL, settings.openAIAPIKey)
        phase = PainelPhase(result)
    }
}

enum PainelPhase: Equatable {
    case loading
    case loaded(PainelQuadro)
    case disabled
    case unauthorized
    case unavailable(String)

    init(_ result: PainelFetchResult) {
        switch result {
        case .loaded(let quadro):
            self = .loaded(quadro)
        case .disabled:
            self = .disabled
        case .unauthorized:
            self = .unauthorized
        case .unavailable(let message):
            self = .unavailable(message)
        }
    }
}

struct PainelView: View {
    @StateObject private var model: PainelModel
    @Environment(\.openURL) private var openURL
    @State private var abaId: String
    @State private var revelados: Set<String> = []

    private let exemplo: Bool
    private let atualiza: Bool

    init(
        model: PainelModel = PainelModel(),
        exemplo: Bool = false,
        atualiza: Bool = true,
        abaInicial: String = "agora"
    ) {
        _model = StateObject(wrappedValue: model)
        self.exemplo = exemplo
        self.atualiza = atualiza
        _abaId = State(initialValue: abaInicial)
    }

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
                    let texto = message.isEmpty ? "Não foi possível carregar o painel" : message
                    status(texto, systemImage: "wifi.exclamationmark")
                case .loaded(let quadro):
                    painel(quadro)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg)
            .navigationTitle("Painel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .task {
            guard atualiza else { return }
            await model.reload()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                if Task.isCancelled { break }
                await model.reload()
            }
        }
    }

    private func status(_ text: String, systemImage: String) -> some View {
        ScrollView {
            ContentUnavailableView(text, systemImage: systemImage)
                .foregroundColor(Theme.textSecondary)
        }
        .refreshable { await model.reload() }
    }

    private func painel(_ quadro: PainelQuadro) -> some View {
        VStack(spacing: 0) {
            if exemplo {
                Text("Exemplo")
                    .font(.caption.weight(.bold))
                    .foregroundColor(PainelCor.ambar)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(PainelCor.ambar.opacity(0.16))
                    .accessibilityLabel("Exemplo")
            }
            PainelPrecisaBar(itens: quadro.precisaDeVoce) { url in
                openURL(url)
            }
            PainelAbaPicker(abas: quadro.abas, selecionada: $abaId)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let aba = abaAtual(quadro) {
                        conteudo(aba, quadro: quadro)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .refreshable { await model.reload() }
        }
    }

    private func abaAtual(_ quadro: PainelQuadro) -> PainelAba? {
        quadro.abas.first { $0.id == abaId } ?? quadro.abas.first
    }

    @ViewBuilder
    private func conteudo(_ aba: PainelAba, quadro: PainelQuadro) -> some View {
        Text(aba.titulo)
            .font(.title2.weight(.semibold))
            .foregroundColor(Theme.heading)
            .accessibilityAddTraits(.isHeader)
        if aba.id == "agora" {
            let falado = quadro.resumoFalado.trimmingCharacters(in: .whitespacesAndNewlines)
            if !falado.isEmpty {
                Text(falado)
                    .font(.body)
                    .foregroundColor(Theme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Theme.bgElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .accessibilityLabel("Resumo. \(falado)")
            }
        }
        if aba.blocos.isEmpty {
            Text("Sem dados.")
                .font(.body)
                .foregroundColor(Theme.textSecondary)
        }
        ForEach(aba.blocos) { bloco in
            PainelCartao(bloco: bloco, revelado: revelados.contains(bloco.id)) {
                guard bloco.sensivel else { return }
                if revelados.contains(bloco.id) {
                    revelados.remove(bloco.id)
                } else {
                    revelados.insert(bloco.id)
                }
            }
        }
    }
}

private struct PainelPrecisaBar: View {
    let itens: [PainelPrecisa]
    let openURL: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Precisa de você: \(itens.count)")
                .font(.headline)
                .foregroundColor(Theme.heading)
                .accessibilityAddTraits(.isHeader)
            if itens.isEmpty {
                Text("Nada espera você.")
                    .font(.subheadline)
                    .foregroundColor(Theme.textSecondary)
            } else {
                ForEach(itens) { item in
                    linha(item)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bgElevated)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func linha(_ item: PainelPrecisa) -> some View {
        if let url = item.url {
            Button {
                openURL(url)
            } label: {
                Text(item.linha)
                    .font(.subheadline)
                    .foregroundColor(Theme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.rotuloAcessivel)
            .accessibilityHint("Abre o link")
        } else {
            Text(item.linha)
                .font(.subheadline)
                .foregroundColor(Theme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(item.rotuloAcessivel)
        }
    }
}

private struct PainelAbaPicker: View {
    let abas: [PainelAba]
    @Binding var selecionada: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(abas) { aba in
                    let ativa = aba.id == selecionada
                    Button {
                        selecionada = aba.id
                    } label: {
                        Text(aba.titulo)
                            .font(.subheadline.weight(ativa ? .semibold : .regular))
                            .multilineTextAlignment(.center)
                            .foregroundColor(ativa ? Theme.heading : Theme.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(ativa ? Theme.accent.opacity(0.22) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(aba.titulo)
                    .accessibilityAddTraits(ativa ? .isSelected : [])
                }
            }
            .padding(4)
        }
        .background(Theme.bg)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Abas do painel")
    }
}

private struct PainelCartao: View {
    let bloco: PainelBloco
    let revelado: Bool
    let toque: () -> Void

    private var mostrarValor: Bool {
        !bloco.sensivel || revelado
    }

    private var borda: Color {
        if bloco.alerta || bloco.estado == .erro { return PainelCor.alerta.opacity(0.55) }
        if bloco.estado == .velho { return PainelCor.ambar.opacity(0.75) }
        return Theme.bgElevatedStroke
    }

    var body: some View {
        Group {
            if bloco.sensivel {
                Button(action: toque) {
                    miolo
                }
                .buttonStyle(.plain)
            } else {
                miolo
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(bloco.rotuloAcessivel(revelado: revelado))
        .accessibilityAddTraits(bloco.sensivel ? .isButton : [])
        .accessibilityHint(bloco.sensivel ? (revelado ? "Oculta o valor" : "Mostra o valor") : "")
        .accessibilityAction {
            if bloco.sensivel { toque() }
        }
    }

    private var miolo: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(bloco.titulo.isEmpty ? "Sem título" : bloco.titulo)
                    .font(.subheadline)
                    .foregroundColor(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if bloco.alerta {
                    Text("Alerta")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(PainelCor.alerta)
                }
            }
            if !mostrarValor {
                Text("Toque para ver")
                    .font(.title.weight(.bold))
                    .foregroundColor(Theme.textSecondary)
            } else if bloco.temValor {
                Text(bloco.numero)
                    .font(.largeTitle.weight(.bold))
                    .foregroundColor(bloco.alerta ? PainelCor.alerta : Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if mostrarValor {
                let comp = bloco.comparacao.trimmingCharacters(in: .whitespacesAndNewlines)
                if !comp.isEmpty {
                    Text(comp)
                        .font(.subheadline)
                        .foregroundColor(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !bloco.fonteLinha.isEmpty {
                    Text(bloco.fonteLinha)
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                }
                if !bloco.itens.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(bloco.itens) { item in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(item.texto.isEmpty ? "—" : item.texto)
                                    .foregroundColor(Theme.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if !item.valor.isEmpty {
                                    Text(item.valor)
                                        .foregroundColor(item.alerta ? PainelCor.alerta : Theme.textSecondary)
                                }
                            }
                            .font(.subheadline)
                        }
                    }
                }
            }
            if bloco.estado != .ok {
                Text(bloco.textoEstado.isEmpty ? faixaPadrao : bloco.textoEstado)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(corFaixa)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bgElevated)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14).stroke(borda, lineWidth: 1)
        )
    }

    private var faixaPadrao: String {
        switch bloco.estado {
        case .ok:
            return ""
        case .velho:
            return "Dados antigos."
        case .vazio:
            return "Sem dados."
        case .erro:
            return "Sem conexão com a ponte."
        }
    }

    private var corFaixa: Color {
        switch bloco.estado {
        case .ok:
            return Theme.textSecondary
        case .velho:
            return PainelCor.ambar
        case .vazio:
            return Theme.textSecondary
        case .erro:
            return PainelCor.alerta
        }
    }
}

#Preview("Exemplo · Agora") {
    PainelView(
        model: PainelModel(preview: .loaded(PainelQuadro.exemplo)),
        exemplo: true,
        atualiza: false,
        abaInicial: "agora"
    )
    .preferredColorScheme(.dark)
}

#Preview("Exemplo · Fábrica") {
    PainelView(
        model: PainelModel(preview: .loaded(PainelQuadro.exemplo)),
        exemplo: true,
        atualiza: false,
        abaInicial: "fabrica"
    )
    .preferredColorScheme(.dark)
}

#Preview("Exemplo · UPA velha") {
    PainelView(
        model: PainelModel(preview: .loaded(PainelQuadro.exemplo)),
        exemplo: true,
        atualiza: false,
        abaInicial: "upa"
    )
    .preferredColorScheme(.dark)
}
