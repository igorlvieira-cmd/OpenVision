// OpenVision - PainelQuadro.swift
// One panel model for abas_v2, the abas map, and the v1 fields.

import Foundation

enum PainelOrigem: Equatable {
    case v2
    case abas
    case antigo
}

enum PainelEstado: String, Equatable {
    case ok
    case velho
    case vazio
    case erro
}

enum PainelDecodeError: Error {
    case raiz
}

enum PainelAbaID {
    static let ordem = ["agora", "fabrica", "upa", "pessoal_sms"]

    static func canonico(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "agora":
            return "agora"
        case "fabrica", "fábrica":
            return "fabrica"
        case "upa":
            return "upa"
        case "pessoal", "sms", "pessoal_sms", "pessoal e sms":
            return "pessoal_sms"
        default:
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    static func titulo(_ id: String) -> String {
        switch id {
        case "agora":
            return "Agora"
        case "fabrica":
            return "Fábrica"
        case "upa":
            return "UPA"
        case "pessoal_sms":
            return "Pessoal e SMS"
        default:
            return id
        }
    }

    static func conhecida(_ id: String) -> Bool {
        ordem.contains(id)
    }
}

enum PainelIdade {
    static func frase(_ seconds: Int) -> String {
        if seconds < 0 { return "" }
        if seconds < 60 { return "há menos de 1 min" }
        if seconds < 3600 {
            let minutes = seconds / 60
            return minutes == 1 ? "há 1 min" : "há \(minutes) min"
        }
        if seconds < 86400 {
            let hours = seconds / 3600
            return hours == 1 ? "há 1 h" : "há \(hours) h"
        }
        let days = seconds / 86400
        return days == 1 ? "há 1 dia" : "há \(days) dias"
    }

    static func asHora(_ iso: String) -> String {
        guard let marker = iso.firstIndex(of: "T") else { return "" }
        let start = iso.index(after: marker)
        guard let end = iso.index(start, offsetBy: 5, limitedBy: iso.endIndex) else { return "" }
        let clock = iso[start..<end]
        let parts = clock.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2 else { return "" }
        guard parts.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return "" }
        return "às \(clock)"
    }
}

struct PainelItem: Equatable, Identifiable {
    var id: String
    var texto: String
    var valor: String
    var alerta: Bool
}

struct PainelBloco: Equatable, Identifiable {
    var id: String
    var titulo: String
    var valor: String
    var unidade: String
    var comparacao: String
    var alerta: Bool
    var sensivel: Bool
    var fonte: String
    var fonteEm: String
    var idadeS: Int
    var estado: PainelEstado
    var textoEstado: String
    var itens: [PainelItem]

    var temValor: Bool {
        let trimmed = valor.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed != "-1"
    }

    var numero: String {
        guard temValor else { return "" }
        let amount = valor.trimmingCharacters(in: .whitespacesAndNewlines)
        let unit = unidade.trimmingCharacters(in: .whitespacesAndNewlines)
        if unit.isEmpty { return amount }
        return "\(amount) \(unit)"
    }

    var horaFonte: String {
        PainelIdade.asHora(fonteEm)
    }

    var fonteLinha: String {
        let hora = horaFonte
        let nome = fonte.trimmingCharacters(in: .whitespacesAndNewlines)
        if hora.isEmpty { return nome }
        if nome.isEmpty { return hora }
        return "\(hora) · \(nome)"
    }

    func rotuloAcessivel(revelado: Bool) -> String {
        let nome = titulo.trimmingCharacters(in: .whitespacesAndNewlines)
        if sensivel && !revelado {
            if nome.isEmpty { return "valor oculto" }
            return "\(nome), valor oculto"
        }
        var parts: [String] = []
        if !nome.isEmpty { parts.append(nome) }
        if temValor { parts.append(numero) }
        if alerta { parts.append("alerta") }
        let comp = comparacao.trimmingCharacters(in: .whitespacesAndNewlines)
        if !comp.isEmpty { parts.append(comp) }
        if !horaFonte.isEmpty { parts.append(horaFonte) }
        let faixa = textoEstado.trimmingCharacters(in: .whitespacesAndNewlines)
        if !faixa.isEmpty && estado != .ok { parts.append(faixa) }
        for item in itens {
            let texto = item.texto.trimmingCharacters(in: .whitespacesAndNewlines)
            let valorItem = item.valor.trimmingCharacters(in: .whitespacesAndNewlines)
            var pedaco = [texto, valorItem].filter { !$0.isEmpty }.joined(separator: " ")
            if item.alerta {
                pedaco = pedaco.isEmpty ? "alerta" : "\(pedaco), alerta"
            }
            if !pedaco.isEmpty { parts.append(pedaco) }
        }
        return parts.joined(separator: ", ")
    }
}

struct PainelPrecisa: Equatable, Identifiable {
    var id: String
    var tipo: String
    var produto: String
    var resumo: String
    var desde: String
    var idadeS: Int
    var link: String

    var linha: String {
        let base = resumo.trimmingCharacters(in: .whitespacesAndNewlines)
        let texto = base.isEmpty ? "Item sem texto" : base
        let idade = PainelIdade.frase(idadeS)
        if idade.isEmpty { return texto }
        return "\(texto) · \(idade)"
    }

    var rotuloAcessivel: String {
        var parts = [linha]
        if !produto.isEmpty { parts.append(produto) }
        if !tipo.isEmpty { parts.append(tipo) }
        return parts.joined(separator: ", ")
    }

    var url: URL? {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(string: trimmed)
    }
}

struct PainelAba: Equatable, Identifiable {
    var id: String
    var titulo: String
    var estado: PainelEstado
    var blocos: [PainelBloco]

    static func ausente(_ id: String) -> PainelAba {
        let titulo = PainelAbaID.titulo(id)
        let texto: String
        switch id {
        case "upa":
            texto = "Sem dados da UPA."
        case "agora":
            texto = "Nada espera você."
        default:
            texto = "Sem dados."
        }
        let bloco = PainelBloco(
            id: "\(id)-vazio",
            titulo: titulo,
            valor: "",
            unidade: "",
            comparacao: "",
            alerta: false,
            sensivel: false,
            fonte: "",
            fonteEm: "",
            idadeS: -1,
            estado: .vazio,
            textoEstado: texto,
            itens: []
        )
        return PainelAba(id: id, titulo: titulo, estado: .vazio, blocos: [bloco])
    }
}

struct PainelQuadro: Equatable {
    var versao: Int
    var geradoEm: String
    var origem: PainelOrigem
    var precisaDeVoce: [PainelPrecisa]
    var resumoFalado: String
    var abas: [PainelAba]

    func aba(_ id: String) -> PainelAba? {
        abas.first { $0.id == id }
    }

    static func decode(_ data: Data) throws -> PainelQuadro {
        let raw = try JSONSerialization.jsonObject(with: data)
        guard let root = raw as? [String: Any] else {
            throw PainelDecodeError.raiz
        }
        if let v2 = root["abas_v2"] as? [String: Any] {
            return quadro(documento: v2, origem: .v2, versaoRaiz: root["versao"])
        }
        if let abas = root["abas"], !(abas is NSNull) {
            return quadroAbas(root)
        }
        let snapshot = try PainelSnapshot.decode(data)
        return PainelQuadro(antigo: snapshot)
    }

    static let exemplo: PainelQuadro = {
        guard let data = exemploJSON.data(using: .utf8),
              let quadro = try? PainelQuadro.decode(data) else {
            return semDados
        }
        return quadro
    }()

    static let semDados = PainelQuadro(
        versao: -1,
        geradoEm: "",
        origem: .antigo,
        precisaDeVoce: [],
        resumoFalado: "",
        abas: completa([])
    )

    static let exemploJSON = """
    {
      "abas_v2": {
        "versao": 2,
        "gerado_em": "2026-12-16T23:04:00-03:00",
        "precisa_de_voce": [
          {
            "id": "1070",
            "tipo": "pergunta",
            "produto": "siclo",
            "resumo": "Pergunta do Siclo",
            "desde": "2026-12-16T22:58:00-03:00",
            "idade_s": 360
          },
          {
            "id": "1071",
            "tipo": "aprovar",
            "produto": "fabrica",
            "resumo": "Aprovar 3 cards da fábrica",
            "desde": "2026-12-16T22:40:00-03:00",
            "idade_s": 1440
          }
        ],
        "resumo_falado": "Responda a pergunta do Siclo. Depois aprove os 3 cards da fábrica.",
        "abas": [
          {
            "id": "agora",
            "titulo": "Agora",
            "estado": "ok",
            "blocos": [
              {
                "id": "espera",
                "titulo": "Itens à sua espera",
                "valor": "2",
                "unidade": "",
                "comparacao": "1 pergunta · 1 aprovação",
                "alerta": true,
                "sensivel": false,
                "fonte": "ponte",
                "fonte_em": "2026-12-16T23:04:00-03:00",
                "idade_s": 20,
                "estado": "ok",
                "texto_estado": "",
                "itens": [
                  {"texto": "Pergunta do Siclo", "valor": "há 6 min", "alerta": true},
                  {"texto": "Aprovar 3 cards", "valor": "há 24 min", "alerta": false}
                ]
              }
            ]
          },
          {
            "id": "fabrica",
            "titulo": "Fábrica",
            "estado": "ok",
            "blocos": [
              {
                "id": "cards_hoje",
                "titulo": "Cards integrados hoje",
                "valor": "27",
                "unidade": "cards",
                "comparacao": "ontem 0 · última hora 2",
                "alerta": false,
                "sensivel": false,
                "fonte": "fab eventos",
                "fonte_em": "2026-12-16T23:00:00-03:00",
                "idade_s": 60,
                "estado": "ok",
                "texto_estado": "",
                "itens": []
              },
              {
                "id": "fila",
                "titulo": "Fila do dono",
                "valor": "3",
                "unidade": "",
                "comparacao": "teto 8 · motor ligado",
                "alerta": false,
                "sensivel": false,
                "fonte": "fab eventos",
                "fonte_em": "2026-12-16T23:00:00-03:00",
                "idade_s": 60,
                "estado": "ok",
                "texto_estado": "",
                "itens": []
              }
            ]
          },
          {
            "id": "upa",
            "titulo": "UPA",
            "estado": "velho",
            "blocos": [
              {
                "id": "atendimentos",
                "titulo": "Atendimentos no turno",
                "valor": "14",
                "unidade": "",
                "comparacao": "pendências 6",
                "alerta": false,
                "sensivel": false,
                "fonte": "upa agregados",
                "fonte_em": "2026-12-16T11:23:00-03:00",
                "idade_s": 39600,
                "estado": "velho",
                "texto_estado": "Dados de 11:23 (há 11 h)",
                "itens": [
                  {"texto": "Pendências", "valor": "6", "alerta": false}
                ]
              }
            ]
          },
          {
            "id": "pessoal_sms",
            "titulo": "Pessoal e SMS",
            "estado": "ok",
            "blocos": [
              {
                "id": "saldo",
                "titulo": "Saldo pessoal",
                "valor": "1280",
                "unidade": "reais",
                "comparacao": "ontem 1300",
                "alerta": false,
                "sensivel": true,
                "fonte": "pessoal",
                "fonte_em": "2026-12-16T22:40:00-03:00",
                "idade_s": 1400,
                "estado": "ok",
                "texto_estado": "",
                "itens": []
              },
              {
                "id": "sms",
                "titulo": "SMS não lidos",
                "valor": "4",
                "unidade": "",
                "comparacao": "última hora 1",
                "alerta": false,
                "sensivel": false,
                "fonte": "sms",
                "fonte_em": "2026-12-16T22:50:00-03:00",
                "idade_s": 800,
                "estado": "ok",
                "texto_estado": "",
                "itens": []
              }
            ]
          }
        ]
      }
    }
    """
}

extension PainelQuadro {
    init(antigo snapshot: PainelSnapshot) {
        versao = snapshot.versao
        geradoEm = snapshot.geradoEm
        origem = .antigo
        resumoFalado = ""
        precisaDeVoce = snapshot.perguntas.map { pergunta in
            PainelPrecisa(
                id: pergunta.id,
                tipo: "pergunta",
                produto: "",
                resumo: pergunta.curta,
                desde: pergunta.ts,
                idadeS: -1,
                link: pergunta.link
            )
        }
        var parciais: [PainelAba] = []
        let agora = Self.blocosAgora(snapshot)
        if !agora.isEmpty {
            parciais.append(PainelAba(id: "agora", titulo: "Agora", estado: .ok, blocos: agora))
        }
        parciais.append(PainelAba(
            id: "fabrica",
            titulo: "Fábrica",
            estado: .ok,
            blocos: Self.blocosFabrica(snapshot)
        ))
        let pessoal = Self.blocosPessoal(snapshot)
        if !pessoal.isEmpty {
            parciais.append(PainelAba(
                id: "pessoal_sms",
                titulo: "Pessoal e SMS",
                estado: .ok,
                blocos: pessoal
            ))
        }
        abas = Self.completa(parciais)
    }

    fileprivate static func quadro(
        documento: [String: Any],
        origem: PainelOrigem,
        versaoRaiz: Any?
    ) -> PainelQuadro {
        let versaoDoc = PainelLeitura.number(documento["versao"])
        let versao = versaoDoc >= 0 ? versaoDoc : PainelLeitura.number(versaoRaiz)
        return PainelQuadro(
            versao: versao,
            geradoEm: PainelLeitura.text(documento["gerado_em"]),
            origem: origem,
            precisaDeVoce: PainelLeitura.precisa(documento["precisa_de_voce"]),
            resumoFalado: PainelLeitura.text(documento["resumo_falado"]),
            abas: completa(PainelLeitura.abas(documento["abas"]))
        )
    }

    fileprivate static func quadroAbas(_ root: [String: Any]) -> PainelQuadro {
        PainelQuadro(
            versao: PainelLeitura.number(root["versao"]),
            geradoEm: PainelLeitura.text(root["gerado_em"]),
            origem: .abas,
            precisaDeVoce: PainelLeitura.precisa(root["precisa_de_voce"]),
            resumoFalado: PainelLeitura.text(root["resumo_falado"]),
            abas: completa(PainelLeitura.abas(root["abas"]))
        )
    }

    fileprivate static func completa(_ recebidas: [PainelAba]) -> [PainelAba] {
        var porID: [String: PainelAba] = [:]
        var extras: [PainelAba] = []
        for aba in recebidas {
            let id = PainelAbaID.canonico(aba.id)
            guard PainelAbaID.conhecida(id) else {
                extras.append(aba)
                continue
            }
            if var existente = porID[id] {
                existente.blocos.append(contentsOf: renomeia(aba.blocos, prefixo: id))
                existente.estado = combina(existente.estado, aba.estado)
                porID[id] = existente
            } else {
                var copia = aba
                copia.id = id
                copia.titulo = PainelAbaID.titulo(id)
                porID[id] = copia
            }
        }
        var resultado: [PainelAba] = []
        for id in PainelAbaID.ordem {
            var aba = porID[id] ?? .ausente(id)
            aba.titulo = PainelAbaID.titulo(id)
            aba.blocos = aba.blocos.map(normaliza)
            resultado.append(aba)
        }
        for var extra in extras {
            extra.blocos = extra.blocos.map(normaliza)
            resultado.append(extra)
        }
        return resultado
    }

    fileprivate static func normaliza(_ bloco: PainelBloco) -> PainelBloco {
        var copia = bloco
        guard copia.estado == .ok, copia.idadeS > 3600 else { return copia }
        copia.estado = .velho
        if copia.textoEstado.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            copia.textoEstado = "Dados com mais de 1 h"
        }
        return copia
    }

    private static func renomeia(_ blocos: [PainelBloco], prefixo: String) -> [PainelBloco] {
        blocos.enumerated().map { index, bloco in
            var copia = bloco
            copia.id = "\(prefixo)-\(index)-\(bloco.id)"
            return copia
        }
    }

    private static func combina(_ esquerda: PainelEstado, _ direita: PainelEstado) -> PainelEstado {
        if esquerda == .erro || direita == .erro { return .erro }
        if esquerda == .velho || direita == .velho { return .velho }
        if esquerda == .vazio && direita == .vazio { return .vazio }
        return .ok
    }

    private static func blocosFabrica(_ snapshot: PainelSnapshot) -> [PainelBloco] {
        let resumo = snapshot.fabrica.resumo
        let motor = resumo.motor.trimmingCharacters(in: .whitespacesAndNewlines)
        var blocos = [
            PainelBloco(
                id: "fila_do_dono",
                titulo: "Fila do dono",
                valor: resumo.filaDoDono < 0 ? "" : String(resumo.filaDoDono),
                unidade: "",
                comparacao: motor.isEmpty ? "" : "motor \(motor)",
                alerta: false,
                sensivel: false,
                fonte: "fábrica",
                fonteEm: snapshot.geradoEm,
                idadeS: snapshot.fabrica.idadeS,
                estado: .ok,
                textoEstado: "",
                itens: resumo.ocorrencias.enumerated().map { index, item in
                    PainelItem(id: "ocorrencia-\(index)", texto: item, valor: "", alerta: false)
                }
            )
        ]
        if resumo.gastoUsdH >= 0 || resumo.tetoUsdH >= 0 {
            let teto = resumo.tetoUsdH >= 0 ? "teto \(decimal(resumo.tetoUsdH))" : ""
            blocos.append(PainelBloco(
                id: "gasto",
                titulo: "Gasto",
                valor: resumo.gastoUsdH >= 0 ? decimal(resumo.gastoUsdH) : "",
                unidade: resumo.gastoUsdH >= 0 ? "US$/h" : "",
                comparacao: teto,
                alerta: false,
                sensivel: false,
                fonte: "fábrica",
                fonteEm: snapshot.geradoEm,
                idadeS: snapshot.fabrica.idadeS,
                estado: .ok,
                textoEstado: "",
                itens: []
            ))
        }
        if !resumo.demandasAbertas.isEmpty {
            blocos.append(PainelBloco(
                id: "demandas",
                titulo: "Demandas abertas",
                valor: String(resumo.demandasAbertas.count),
                unidade: "",
                comparacao: "",
                alerta: false,
                sensivel: false,
                fonte: "fábrica",
                fonteEm: snapshot.geradoEm,
                idadeS: snapshot.fabrica.idadeS,
                estado: .ok,
                textoEstado: "",
                itens: resumo.demandasAbertas.enumerated().map { index, demanda in
                    let nome = demanda.produto.isEmpty ? demanda.chave : demanda.produto
                    let aprovados = demanda.aprovados < 0 ? 0 : demanda.aprovados
                    let total = demanda.total < 0 ? 0 : demanda.total
                    return PainelItem(
                        id: "demanda-\(index)",
                        texto: nome,
                        valor: "\(aprovados) de \(total)",
                        alerta: false
                    )
                }
            ))
        }
        return blocos
    }

    private static func blocosAgora(_ snapshot: PainelSnapshot) -> [PainelBloco] {
        var blocos: [PainelBloco] = []
        if !snapshot.perguntas.isEmpty {
            blocos.append(PainelBloco(
                id: "perguntas",
                titulo: "Perguntas abertas",
                valor: String(snapshot.perguntas.count),
                unidade: "",
                comparacao: "",
                alerta: false,
                sensivel: false,
                fonte: "ponte",
                fonteEm: snapshot.geradoEm,
                idadeS: -1,
                estado: .ok,
                textoEstado: "",
                itens: snapshot.perguntas.map { pergunta in
                    let texto = pergunta.curta.isEmpty ? "Pergunta sem texto" : pergunta.curta
                    return PainelItem(
                        id: pergunta.id,
                        texto: texto,
                        valor: pergunta.opcoes.joined(separator: " · "),
                        alerta: false
                    )
                }
            ))
        }
        let contagens = [
            snapshot.filas.museEsperando,
            snapshot.filas.grokEsperando,
            snapshot.filas.avisosPorFalar
        ]
        let conhecidas = contagens.filter { $0 >= 0 }
        if !conhecidas.isEmpty || !snapshot.filas.itens.isEmpty {
            blocos.append(PainelBloco(
                id: "filas",
                titulo: "Filas",
                valor: conhecidas.isEmpty ? "" : String(conhecidas.reduce(0, +)),
                unidade: "",
                comparacao: "",
                alerta: false,
                sensivel: false,
                fonte: "ponte",
                fonteEm: snapshot.geradoEm,
                idadeS: -1,
                estado: .ok,
                textoEstado: "",
                itens: snapshot.filas.itens.map { item in
                    PainelItem(id: item.id, texto: item.texto, valor: item.destino, alerta: false)
                }
            ))
        }
        return blocos
    }

    private static func blocosPessoal(_ snapshot: PainelSnapshot) -> [PainelBloco] {
        let mensagens = snapshot.chats.muse + snapshot.chats.tecnico
        guard !mensagens.isEmpty else { return [] }
        return [
            PainelBloco(
                id: "mensagens",
                titulo: "Mensagens",
                valor: String(mensagens.count),
                unidade: "",
                comparacao: "",
                alerta: false,
                sensivel: false,
                fonte: "chats",
                fonteEm: snapshot.geradoEm,
                idadeS: -1,
                estado: .ok,
                textoEstado: "",
                itens: mensagens.enumerated().map { index, mensagem in
                    let texto = mensagem.texto.isEmpty ? "—" : mensagem.texto
                    return PainelItem(id: "mensagem-\(index)", texto: texto, valor: mensagem.de, alerta: false)
                }
            )
        ]
    }

    private static func decimal(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

private enum PainelLeitura {
    static func text(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "" }
        if let text = value as? String { return text }
        guard let number = value as? NSNumber else { return "" }
        if isBool(number) { return number.boolValue ? "true" : "false" }
        if isDecimal(number) {
            let amount = number.doubleValue
            if amount.rounded() == amount { return String(Int(amount)) }
            return String(amount)
        }
        return String(number.intValue)
    }

    static func number(_ value: Any?) -> Int {
        guard let value, !(value is NSNull) else { return -1 }
        if let text = value as? String { return Int(text) ?? -1 }
        guard let number = value as? NSNumber, !isBool(number) else { return -1 }
        if isDecimal(number) { return Int(number.doubleValue) }
        return number.intValue
    }

    static func flag(_ value: Any?) -> Bool {
        guard let value, !(value is NSNull) else { return false }
        if let text = value as? String { return text == "true" || text == "1" }
        guard let number = value as? NSNumber, isBool(number) else { return false }
        return number.boolValue
    }

    static func precisa(_ value: Any?) -> [PainelPrecisa] {
        guard let list = value as? [Any] else { return [] }
        var result: [PainelPrecisa] = []
        for (index, item) in list.enumerated() {
            guard let body = item as? [String: Any] else { continue }
            let resumo = text(body["resumo"])
            let desde = text(body["desde"])
            let tipo = text(body["tipo"])
            var id = text(body["id"])
            if id.isEmpty { id = "\(tipo)|\(resumo)|\(desde)|\(index)" }
            result.append(PainelPrecisa(
                id: id,
                tipo: tipo,
                produto: text(body["produto"]),
                resumo: resumo,
                desde: desde,
                idadeS: number(body["idade_s"]),
                link: text(body["link"])
            ))
        }
        return result
    }

    static func abas(_ value: Any?) -> [PainelAba] {
        if let list = value as? [Any] {
            return list.enumerated().compactMap { index, item in
                guard let body = item as? [String: Any] else { return nil }
                return aba(body, fallbackID: "aba-\(index)", forcedID: nil)
            }
        }
        guard let dict = value as? [String: Any] else { return [] }
        let preferred = ["agora", "fabrica", "fábrica", "upa", "pessoal", "sms", "pessoal_sms"]
        var keys: [String] = []
        for key in preferred where dict[key] != nil { keys.append(key) }
        for key in dict.keys.sorted() where !keys.contains(key) { keys.append(key) }
        return keys.compactMap { key in
            guard let body = dict[key] as? [String: Any] else { return nil }
            return aba(body, fallbackID: key, forcedID: key)
        }
    }

    private static func aba(
        _ body: [String: Any],
        fallbackID: String,
        forcedID: String?
    ) -> PainelAba {
        let raw = forcedID ?? text(body["id"])
        let id = PainelAbaID.canonico(raw.isEmpty ? fallbackID : raw)
        let nome = text(body["titulo"])
        let titulo = PainelAbaID.conhecida(id) || nome.isEmpty ? PainelAbaID.titulo(id) : nome
        return PainelAba(
            id: id,
            titulo: titulo,
            estado: estado(body["estado"]),
            blocos: blocos(body["blocos"], aba: id)
        )
    }

    private static func blocos(_ value: Any?, aba: String) -> [PainelBloco] {
        guard let list = value as? [Any] else { return [] }
        var result: [PainelBloco] = []
        for (index, item) in list.enumerated() {
            guard let body = item as? [String: Any] else { continue }
            let fallback = "\(aba)-\(index)"
            let id = text(body["id"]).isEmpty ? fallback : text(body["id"])
            result.append(PainelBloco(
                id: id,
                titulo: text(body["titulo"]),
                valor: text(body["valor"]),
                unidade: text(body["unidade"]),
                comparacao: text(body["comparacao"]),
                alerta: flag(body["alerta"]),
                sensivel: flag(body["sensivel"]),
                fonte: text(body["fonte"]),
                fonteEm: text(body["fonte_em"]),
                idadeS: number(body["idade_s"]),
                estado: estado(body["estado"]),
                textoEstado: text(body["texto_estado"]),
                itens: itens(body["itens"], prefix: id)
            ))
        }
        return result
    }

    private static func itens(_ value: Any?, prefix: String) -> [PainelItem] {
        guard let list = value as? [Any] else { return [] }
        var result: [PainelItem] = []
        for (index, item) in list.enumerated() {
            guard let body = item as? [String: Any] else { continue }
            result.append(PainelItem(
                id: "\(prefix)-\(index)",
                texto: text(body["texto"]),
                valor: text(body["valor"]),
                alerta: flag(body["alerta"])
            ))
        }
        return result
    }

    private static func estado(_ value: Any?) -> PainelEstado {
        switch text(value) {
        case "velho":
            return .velho
        case "vazio":
            return .vazio
        case "erro":
            return .erro
        default:
            return .ok
        }
    }

    private static func isBool(_ number: NSNumber) -> Bool {
        let kind = String(cString: number.objCType)
        return kind == "c" || kind == "B"
    }

    private static func isDecimal(_ number: NSNumber) -> Bool {
        let kind = String(cString: number.objCType)
        return kind == "d" || kind == "f"
    }
}
