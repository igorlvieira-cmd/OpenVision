// OpenVision - PainelDecodingTests.swift
// The panel contract defaults missing text to "" and missing numbers to -1.

import XCTest
@testable import OpenVision

final class PainelDecodingTests: XCTestCase {

    func testFullSampleDecodes() throws {
        let snapshot = try PainelSnapshot.decode(Self.fullSample)
        XCTAssertEqual(snapshot.versao, 1)
        XCTAssertEqual(snapshot.geradoEm, "2026-12-16T14:00:00Z")
        XCTAssertEqual(snapshot.fabrica.idadeS, 90)
        XCTAssertEqual(snapshot.fabrica.resumo.motor, "ligado")
        XCTAssertEqual(snapshot.fabrica.resumo.gastoUsdH, 1.25)
        XCTAssertEqual(snapshot.fabrica.resumo.tetoUsdH, 4)
        XCTAssertEqual(snapshot.fabrica.resumo.filaDoDono, 2)
        XCTAssertEqual(snapshot.fabrica.resumo.diretoresDePe, "ana, bruno")
        XCTAssertEqual(snapshot.fabrica.resumo.ocorrencias, ["fila alta"])
        XCTAssertEqual(snapshot.fabrica.resumo.demandasAbertas.first?.chave, "D1")
        XCTAssertEqual(snapshot.fabrica.resumo.demandasAbertas.first?.aprovados, 1)
        XCTAssertEqual(snapshot.fabrica.resumo.demandasAbertas.first?.total, 3)
        XCTAssertEqual(snapshot.fabrica.resumo.demandasAbertas.first?.fraction ?? 0, 1.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(snapshot.contextos.muse, 30)
        XCTAssertEqual(snapshot.contextos.grok, 120)
        XCTAssertEqual(snapshot.chats.muse.map(\.texto), ["olá"])
        XCTAssertEqual(snapshot.chats.tecnico.map(\.de), ["técnico"])
        XCTAssertEqual(snapshot.filas.museEsperando, 1)
        XCTAssertEqual(snapshot.filas.itens.first?.destino, "muse")
        XCTAssertEqual(snapshot.perguntas.first?.curta, "Pode seguir?")
        XCTAssertEqual(snapshot.perguntas.first?.opcoes, ["sim", "não"])
        XCTAssertEqual(snapshot.perguntas.first?.link, "https://ponte.caedr.ai/p/1")
    }

    func testMissingFieldsDefault() throws {
        let snapshot = try PainelSnapshot.decode(Data("{}".utf8))
        XCTAssertEqual(snapshot.versao, -1)
        XCTAssertEqual(snapshot.geradoEm, "")
        XCTAssertEqual(snapshot.fabrica, .empty)
        XCTAssertEqual(snapshot.contextos, .empty)
        XCTAssertEqual(snapshot.chats, .empty)
        XCTAssertEqual(snapshot.filas, .empty)
        XCTAssertTrue(snapshot.perguntas.isEmpty)
    }

    func testNullsAndPartialObjectsDefault() throws {
        let json = """
        {
          "versao": null,
          "gerado_em": null,
          "fabrica": { "resumo": { "motor": null, "gasto_usd_h": null, "demandas_abertas": [ { } ] } },
          "contextos": { "muse": null },
          "chats": { "muse": [ { "texto": "só isso" } ] },
          "filas": null,
          "perguntas": [ { "curta": "oi", "opcoes": null } ],
          "campo_desconhecido": { "qualquer": true }
        }
        """.data(using: .utf8)!
        let snapshot = try PainelSnapshot.decode(json)
        XCTAssertEqual(snapshot.versao, -1)
        XCTAssertEqual(snapshot.geradoEm, "")
        XCTAssertEqual(snapshot.fabrica.escritoEm, -1)
        XCTAssertEqual(snapshot.fabrica.idadeS, -1)
        XCTAssertEqual(snapshot.fabrica.resumo.motor, "")
        XCTAssertEqual(snapshot.fabrica.resumo.gastoUsdH, -1)
        XCTAssertEqual(snapshot.fabrica.resumo.filaDoDono, -1)
        XCTAssertEqual(snapshot.fabrica.resumo.demandasAbertas.first?.aprovados, -1)
        XCTAssertEqual(snapshot.fabrica.resumo.demandasAbertas.first?.total, -1)
        XCTAssertEqual(snapshot.contextos.muse, -1)
        XCTAssertEqual(snapshot.contextos.grok, -1)
        XCTAssertEqual(snapshot.chats.muse.first?.id, -1)
        XCTAssertEqual(snapshot.chats.muse.first?.texto, "só isso")
        XCTAssertEqual(snapshot.chats.tecnico, [])
        XCTAssertEqual(snapshot.filas, .empty)
        XCTAssertEqual(snapshot.perguntas.first?.curta, "oi")
        XCTAssertEqual(snapshot.perguntas.first?.opcoes, [])
        XCTAssertEqual(snapshot.perguntas.first?.link, "")
    }

    func testSkipsBrokenListItems() throws {
        let json = """
        { "fabrica": { "resumo": { "ocorrencias": ["ok", 2, {"ruim": true}], "demandas_abertas": [null, {"chave": "A"}] } } }
        """.data(using: .utf8)!
        let snapshot = try PainelSnapshot.decode(json)
        XCTAssertEqual(snapshot.fabrica.resumo.ocorrencias, ["ok", "2"])
        XCTAssertEqual(snapshot.fabrica.resumo.demandasAbertas.map(\.chave), ["A"])
    }

    func testFreshnessLabel() {
        XCTAssertEqual(PainelFreshness.label(seconds: -1), "sem atualização")
        XCTAssertEqual(PainelFreshness.label(seconds: 15), "atualizado há menos de 1 min")
        XCTAssertEqual(PainelFreshness.label(seconds: 90), "atualizado há 1 min")
        XCTAssertEqual(PainelFreshness.label(seconds: 300), "atualizado há 5 min")
    }

    func testPanelURLDropsV1Path() {
        let url = PainelService.url(baseURL: "https://ponte.caedr.ai/v1")
        XCTAssertEqual(url?.absoluteString, "https://ponte.caedr.ai/assistente/painel")
    }

    private static let fullSample = """
    {
      "versao": 1,
      "gerado_em": "2026-12-16T14:00:00Z",
      "extra": "ignorado",
      "fabrica": {
        "escrito_em": 1765890000,
        "idade_s": 90,
        "resumo": {
          "motor": "ligado",
          "gasto_usd_h": 1.25,
          "teto_usd_h": 4,
          "fila_do_dono": 2,
          "diretores_de_pe": "ana, bruno",
          "ocorrencias": ["fila alta"],
          "demandas_abertas": [{ "chave": "D1", "produto": "laudo", "aprovados": 1, "total": 3 }]
        }
      },
      "contextos": { "muse": 30, "grok": 120, "painel": 10 },
      "chats": {
        "muse": [{ "id": 7, "em": "2026-12-16T13:55:00Z", "de": "muse", "tipo": "fala", "texto": "olá" }],
        "tecnico": [{ "id": 8, "em": "2026-12-16T13:56:00Z", "de": "técnico", "tipo": "nota", "texto": "ok" }]
      },
      "filas": {
        "muse_esperando": 1,
        "grok_esperando": 0,
        "avisos_por_falar": 2,
        "itens": [{ "id": "q1", "destino": "muse", "desde": "2026-12-16T13:50:00Z", "texto": "aguardando" }]
      },
      "perguntas": [{
        "id": 9,
        "ts": "2026-12-16T13:58:00Z",
        "curta": "Pode seguir?",
        "opcoes": ["sim", "não"],
        "link": "https://ponte.caedr.ai/p/1"
      }]
    }
    """.data(using: .utf8)!
}
