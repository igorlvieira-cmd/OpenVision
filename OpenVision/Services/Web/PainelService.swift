// OpenVision - PainelService.swift
// Read-only panel for the ponte bridge: GET {host}/assistente/painel.
//
// The OpenAI base URL ends in /v1. Like /alerts, this endpoint lives at the host root
// and uses the same Bearer token. The contract is v1: nothing is null. Missing text
// decodes as "", missing numbers as -1, missing lists as []. Unknown keys are ignored.

import Foundation

enum PainelFetchResult: Equatable {
    case loaded(PainelSnapshot)
    case disabled
    case unauthorized
    case unavailable(String)
}

enum PainelService {
    /// Host root of the configured OpenAI base URL, path replaced.
    /// `https://ponte.caedr.ai/v1` → `https://ponte.caedr.ai/assistente/painel`.
    static func url(baseURL: String) -> URL? {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var comps = URLComponents(string: trimmed) else { return nil }
        comps.path = "/assistente/painel"
        comps.query = nil
        comps.fragment = nil
        return comps.url
    }

    static func fetch(baseURL: String, apiKey: String, session: URLSession = .shared) async -> PainelFetchResult {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return .unauthorized }
        guard let url = url(baseURL: baseURL) else {
            return .unavailable("Endereço da ponte inválido")
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        do {
            let (data, response) = try await session.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            switch code {
            case 200:
                do {
                    return .loaded(try PainelSnapshot.decode(data))
                } catch {
                    return .unavailable("Resposta do painel ilegível")
                }
            case 401:
                return .unauthorized
            case 404:
                return .disabled
            default:
                return .unavailable("A ponte respondeu \(code)")
            }
        } catch {
            return .unavailable("Sem conexão com a ponte")
        }
    }
}

enum PainelFreshness {
    /// Age in seconds. -1 means the bridge did not send a value.
    static func label(seconds: Int) -> String {
        if seconds < 0 { return "sem atualização" }
        if seconds < 60 { return "atualizado há menos de 1 min" }
        let minutes = seconds / 60
        if minutes == 1 { return "atualizado há 1 min" }
        return "atualizado há \(minutes) min"
    }
}

enum PainelFormat {
    static func count(_ value: Int) -> String {
        value < 0 ? "—" : "\(value)"
    }

    static func usdPerHour(_ value: Double) -> String {
        guard value >= 0 else { return "—" }
        return String(format: "US$ %.2f/h", value)
    }
}

struct PainelSnapshot: Equatable, Decodable {
    var versao: Int
    var geradoEm: String
    var fabrica: PainelFabrica
    var contextos: PainelContextos
    var chats: PainelChats
    var filas: PainelFilas
    var perguntas: [PainelPergunta]

    static func decode(_ data: Data) throws -> PainelSnapshot {
        try JSONDecoder().decode(PainelSnapshot.self, from: data)
    }

    enum CodingKeys: String, CodingKey {
        case versao
        case geradoEm = "gerado_em"
        case fabrica, contextos, chats, filas, perguntas
    }

    init(versao: Int, geradoEm: String, fabrica: PainelFabrica, contextos: PainelContextos, chats: PainelChats, filas: PainelFilas, perguntas: [PainelPergunta]) {
        self.versao = versao
        self.geradoEm = geradoEm
        self.fabrica = fabrica
        self.contextos = contextos
        self.chats = chats
        self.filas = filas
        self.perguntas = perguntas
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        versao = PainelJSON.int(c, .versao)
        geradoEm = PainelJSON.string(c, .geradoEm)
        fabrica = PainelJSON.object(c, .fabrica) ?? .empty
        contextos = PainelJSON.object(c, .contextos) ?? .empty
        chats = PainelJSON.object(c, .chats) ?? .empty
        filas = PainelJSON.object(c, .filas) ?? .empty
        perguntas = PainelJSON.objects(c, .perguntas)
    }
}

struct PainelFabrica: Equatable, Decodable {
    var escritoEm: Double
    var idadeS: Int
    var resumo: PainelResumo

    static let empty = PainelFabrica(escritoEm: -1, idadeS: -1, resumo: .empty)

    enum CodingKeys: String, CodingKey {
        case escritoEm = "escrito_em"
        case idadeS = "idade_s"
        case resumo
    }

    init(escritoEm: Double, idadeS: Int, resumo: PainelResumo) {
        self.escritoEm = escritoEm
        self.idadeS = idadeS
        self.resumo = resumo
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        escritoEm = PainelJSON.double(c, .escritoEm)
        idadeS = PainelJSON.int(c, .idadeS)
        resumo = PainelJSON.object(c, .resumo) ?? .empty
    }
}

struct PainelResumo: Equatable, Decodable {
    var motor: String
    var gastoUsdH: Double
    var tetoUsdH: Double
    var filaDoDono: Int
    var diretoresDePe: String
    var ocorrencias: [String]
    var demandasAbertas: [PainelDemanda]

    static let empty = PainelResumo(
        motor: "", gastoUsdH: -1, tetoUsdH: -1, filaDoDono: -1,
        diretoresDePe: "", ocorrencias: [], demandasAbertas: []
    )

    enum CodingKeys: String, CodingKey {
        case motor
        case gastoUsdH = "gasto_usd_h"
        case tetoUsdH = "teto_usd_h"
        case filaDoDono = "fila_do_dono"
        case diretoresDePe = "diretores_de_pe"
        case ocorrencias
        case demandasAbertas = "demandas_abertas"
    }

    init(motor: String, gastoUsdH: Double, tetoUsdH: Double, filaDoDono: Int, diretoresDePe: String, ocorrencias: [String], demandasAbertas: [PainelDemanda]) {
        self.motor = motor
        self.gastoUsdH = gastoUsdH
        self.tetoUsdH = tetoUsdH
        self.filaDoDono = filaDoDono
        self.diretoresDePe = diretoresDePe
        self.ocorrencias = ocorrencias
        self.demandasAbertas = demandasAbertas
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        motor = PainelJSON.string(c, .motor)
        gastoUsdH = PainelJSON.double(c, .gastoUsdH)
        tetoUsdH = PainelJSON.double(c, .tetoUsdH)
        filaDoDono = PainelJSON.int(c, .filaDoDono)
        diretoresDePe = PainelJSON.string(c, .diretoresDePe)
        ocorrencias = PainelJSON.strings(c, .ocorrencias)
        demandasAbertas = PainelJSON.objects(c, .demandasAbertas)
    }
}

struct PainelDemanda: Equatable, Decodable, Identifiable {
    var chave: String
    var produto: String
    var aprovados: Int
    var total: Int

    var id: String { "\(chave)|\(produto)" }

    /// 0...1. Missing or zero totals stay empty.
    var fraction: Double {
        guard total > 0, aprovados >= 0 else { return 0 }
        return min(1, Double(aprovados) / Double(total))
    }

    enum CodingKeys: String, CodingKey {
        case chave, produto, aprovados, total
    }

    init(chave: String, produto: String, aprovados: Int, total: Int) {
        self.chave = chave
        self.produto = produto
        self.aprovados = aprovados
        self.total = total
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chave = PainelJSON.string(c, .chave)
        produto = PainelJSON.string(c, .produto)
        aprovados = PainelJSON.int(c, .aprovados)
        total = PainelJSON.int(c, .total)
    }
}

struct PainelContextos: Equatable, Decodable {
    var muse: Int
    var grok: Int
    var painel: Int

    static let empty = PainelContextos(muse: -1, grok: -1, painel: -1)

    enum CodingKeys: String, CodingKey {
        case muse, grok, painel
    }

    init(muse: Int, grok: Int, painel: Int) {
        self.muse = muse
        self.grok = grok
        self.painel = painel
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        muse = PainelJSON.int(c, .muse)
        grok = PainelJSON.int(c, .grok)
        painel = PainelJSON.int(c, .painel)
    }
}

struct PainelChatMessage: Equatable, Decodable {
    var id: Int
    var em: String
    var de: String
    var tipo: String
    var texto: String

    enum CodingKeys: String, CodingKey {
        case id, em, de, tipo, texto
    }

    init(id: Int, em: String, de: String, tipo: String, texto: String) {
        self.id = id
        self.em = em
        self.de = de
        self.tipo = tipo
        self.texto = texto
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = PainelJSON.int(c, .id)
        em = PainelJSON.string(c, .em)
        de = PainelJSON.string(c, .de)
        tipo = PainelJSON.string(c, .tipo)
        texto = PainelJSON.string(c, .texto)
    }
}

struct PainelChats: Equatable, Decodable {
    var muse: [PainelChatMessage]
    var tecnico: [PainelChatMessage]

    static let empty = PainelChats(muse: [], tecnico: [])

    enum CodingKeys: String, CodingKey {
        case muse, tecnico
    }

    init(muse: [PainelChatMessage], tecnico: [PainelChatMessage]) {
        self.muse = muse
        self.tecnico = tecnico
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        muse = PainelJSON.objects(c, .muse)
        tecnico = PainelJSON.objects(c, .tecnico)
    }
}

struct PainelFilaItem: Equatable, Decodable, Identifiable {
    var id: String
    var destino: String
    var desde: String
    var texto: String

    enum CodingKeys: String, CodingKey {
        case id, destino, desde, texto
    }

    init(id: String, destino: String, desde: String, texto: String) {
        self.id = id
        self.destino = destino
        self.desde = desde
        self.texto = texto
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = PainelJSON.string(c, .id)
        destino = PainelJSON.string(c, .destino)
        desde = PainelJSON.string(c, .desde)
        texto = PainelJSON.string(c, .texto)
        id = raw.isEmpty ? "\(destino)|\(desde)|\(texto)" : raw
    }
}

struct PainelFilas: Equatable, Decodable {
    var museEsperando: Int
    var grokEsperando: Int
    var avisosPorFalar: Int
    var itens: [PainelFilaItem]

    static let empty = PainelFilas(museEsperando: -1, grokEsperando: -1, avisosPorFalar: -1, itens: [])

    enum CodingKeys: String, CodingKey {
        case museEsperando = "muse_esperando"
        case grokEsperando = "grok_esperando"
        case avisosPorFalar = "avisos_por_falar"
        case itens
    }

    init(museEsperando: Int, grokEsperando: Int, avisosPorFalar: Int, itens: [PainelFilaItem]) {
        self.museEsperando = museEsperando
        self.grokEsperando = grokEsperando
        self.avisosPorFalar = avisosPorFalar
        self.itens = itens
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        museEsperando = PainelJSON.int(c, .museEsperando)
        grokEsperando = PainelJSON.int(c, .grokEsperando)
        avisosPorFalar = PainelJSON.int(c, .avisosPorFalar)
        itens = PainelJSON.objects(c, .itens)
    }
}

struct PainelPergunta: Equatable, Decodable, Identifiable {
    var id: String
    var ts: String
    var curta: String
    var opcoes: [String]
    var link: String

    enum CodingKeys: String, CodingKey {
        case id, ts, curta, opcoes, link
    }

    init(id: String, ts: String, curta: String, opcoes: [String], link: String) {
        self.id = id
        self.ts = ts
        self.curta = curta
        self.opcoes = opcoes
        self.link = link
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = PainelJSON.string(c, .id)
        ts = PainelJSON.string(c, .ts)
        curta = PainelJSON.string(c, .curta)
        opcoes = PainelJSON.strings(c, .opcoes)
        link = PainelJSON.string(c, .link)
        id = raw.isEmpty ? "\(ts)|\(curta)" : raw
    }
}

/// Defaults for the v1 contract: missing text is "", missing numbers are -1.
enum PainelJSON {
    static func string<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String {
        guard c.contains(key) else { return "" }
        if (try? c.decodeNil(forKey: key)) == true { return "" }
        if let value = try? c.decode(String.self, forKey: key) { return value }
        if let value = try? c.decode(Int.self, forKey: key) { return String(value) }
        if let value = try? c.decode(Double.self, forKey: key) { return String(value) }
        return ""
    }

    static func int<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Int {
        guard c.contains(key) else { return -1 }
        if (try? c.decodeNil(forKey: key)) == true { return -1 }
        if let value = try? c.decode(Int.self, forKey: key) { return value }
        if let value = try? c.decode(Double.self, forKey: key) { return Int(value) }
        if let value = try? c.decode(String.self, forKey: key), let parsed = Int(value) { return parsed }
        return -1
    }

    static func double<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Double {
        guard c.contains(key) else { return -1 }
        if (try? c.decodeNil(forKey: key)) == true { return -1 }
        if let value = try? c.decode(Double.self, forKey: key) { return value }
        if let value = try? c.decode(Int.self, forKey: key) { return Double(value) }
        if let value = try? c.decode(String.self, forKey: key), let parsed = Double(value) { return parsed }
        return -1
    }

    static func object<K: CodingKey, T: Decodable>(_ c: KeyedDecodingContainer<K>, _ key: K) -> T? {
        guard c.contains(key) else { return nil }
        if (try? c.decodeNil(forKey: key)) == true { return nil }
        return try? c.decode(T.self, forKey: key)
    }

    static func strings<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [String] {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) != true else { return [] }
        guard var array = try? c.nestedUnkeyedContainer(forKey: key) else { return [] }
        var result: [String] = []
        while !array.isAtEnd {
            if let value = try? array.decode(String.self) {
                result.append(value)
            } else if let value = try? array.decode(Int.self) {
                result.append(String(value))
            } else if (try? array.decode(PainelJSONSkip.self)) != nil {
                continue
            } else {
                break
            }
        }
        return result
    }

    static func objects<K: CodingKey, T: Decodable>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [T] {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) != true else { return [] }
        guard var array = try? c.nestedUnkeyedContainer(forKey: key) else { return [] }
        var result: [T] = []
        while !array.isAtEnd {
            if let value = try? array.decode(T.self) {
                result.append(value)
            } else if (try? array.decode(PainelJSONSkip.self)) != nil {
                continue
            } else {
                break
            }
        }
        return result
    }
}

/// Consumes one JSON value so a bad array element does not stall the decoder.
private struct PainelJSONSkip: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { return }
        if (try? c.decode(Bool.self)) != nil { return }
        if (try? c.decode(Double.self)) != nil { return }
        if (try? c.decode(String.self)) != nil { return }
        if (try? c.decode([PainelJSONSkip].self)) != nil { return }
        if (try? c.decode([String: PainelJSONSkip].self)) != nil { return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "valor JSON não reconhecido")
    }
}
