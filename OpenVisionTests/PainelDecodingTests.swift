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

    func testAbasV2WinsOverAbasAndAntigo() throws {
        let quadro = try PainelQuadro.decode(Self.v2OverLegacy)
        XCTAssertEqual(quadro.origem, .v2)
        XCTAssertEqual(quadro.versao, 2)
        XCTAssertEqual(quadro.resumoFalado, "Responda a pergunta do Siclo.")
        XCTAssertEqual(quadro.precisaDeVoce.first?.linha, "Pergunta do Siclo · há 6 min")
        let cards = quadro.aba("fabrica")?.blocos.first { $0.id == "cards_hoje" }
        XCTAssertEqual(cards?.valor, "27")
        XCTAssertEqual(cards?.numero, "27 cards")
        XCTAssertEqual(cards?.horaFonte, "às 23:00")
        XCTAssertEqual(quadro.abas.map(\.id), ["agora", "fabrica", "upa", "pessoal_sms"])
        XCTAssertFalse(quadro.precisaDeVoce.contains { $0.resumo == "nao usar" })
    }

    func testFallbackAbasMergesPessoalAndSMS() throws {
        let quadro = try PainelQuadro.decode(Self.abasOnly)
        XCTAssertEqual(quadro.origem, .abas)
        let cards = quadro.aba("fabrica")?.blocos.first { $0.id == "cards_hoje" }
        XCTAssertEqual(cards?.valor, "27")
        let pessoal = quadro.aba("pessoal_sms")
        XCTAssertEqual(pessoal?.titulo, "Pessoal e SMS")
        let titulos = Set(pessoal?.blocos.map(\.titulo) ?? [])
        XCTAssertTrue(titulos.contains("Saldo"))
        XCTAssertTrue(titulos.contains("SMS não lidos"))
        let saldo = pessoal?.blocos.first { $0.titulo == "Saldo" }
        XCTAssertEqual(saldo?.sensivel, true)
        XCTAssertEqual(saldo?.valor, "10")
        XCTAssertFalse(quadro.precisaDeVoce.contains { $0.resumo == "nao usar" })
        XCTAssertNil(quadro.aba("fabrica")?.blocos.first { $0.id == "fila_do_dono" })
    }

    func testFallbackAntigoBuildsFabricaAndPerguntas() throws {
        let quadro = try PainelQuadro.decode(Self.fullSample)
        XCTAssertEqual(quadro.origem, .antigo)
        XCTAssertEqual(quadro.precisaDeVoce.first?.resumo, "Pode seguir?")
        XCTAssertEqual(quadro.precisaDeVoce.first?.linha, "Pode seguir?")
        XCTAssertEqual(quadro.precisaDeVoce.first?.link, "https://ponte.caedr.ai/p/1")
        let fila = quadro.aba("fabrica")?.blocos.first { $0.id == "fila_do_dono" }
        XCTAssertEqual(fila?.valor, "2")
        XCTAssertEqual(fila?.comparacao, "motor ligado")
        XCTAssertEqual(quadro.aba("upa")?.estado, .vazio)
        XCTAssertEqual(quadro.aba("upa")?.blocos.first?.textoEstado, "Sem dados da UPA.")
        let textos = quadro.aba("pessoal_sms")?.blocos.flatMap(\.itens).map(\.texto) ?? []
        XCTAssertTrue(textos.contains("olá"))
        let titulos = ["Agora", "Fábrica", "UPA", "Pessoal e SMS"]
        XCTAssertEqual(quadro.abas.map(\.titulo), titulos)
    }

    func testVelhoWhenIdadePassesOneHour() throws {
        let quadro = try PainelQuadro.decode(Self.velhoSample)
        let antigo = quadro.aba("upa")?.blocos.first { $0.id == "a" }
        let fresco = quadro.aba("upa")?.blocos.first { $0.id == "b" }
        XCTAssertEqual(antigo?.estado, .velho)
        XCTAssertEqual(antigo?.valor, "14")
        XCTAssertEqual(antigo?.textoEstado, "Dados com mais de 1 h")
        let rotulo = antigo?.rotuloAcessivel(revelado: true) ?? ""
        XCTAssertTrue(rotulo.contains("14"))
        XCTAssertTrue(rotulo.contains("Dados com mais de 1 h"))
        XCTAssertEqual(fresco?.estado, .ok)
        let frescoRotulo = fresco?.rotuloAcessivel(revelado: true) ?? ""
        XCTAssertFalse(frescoRotulo.contains("Dados com mais de 1 h"))
    }

    func testVazioKeepsTextoEstado() throws {
        let quadro = try PainelQuadro.decode(Self.vazioSample)
        let bloco = quadro.aba("upa")?.blocos.first { $0.id == "u" }
        XCTAssertEqual(bloco?.estado, .vazio)
        XCTAssertEqual(bloco?.textoEstado, "Sem dados da UPA desde 12:50")
        XCTAssertEqual(bloco?.temValor, false)
    }

    func testErroKeepsTextoEstado() throws {
        let quadro = try PainelQuadro.decode(Self.erroSample)
        let bloco = quadro.aba("fabrica")?.blocos.first { $0.id == "g" }
        XCTAssertEqual(bloco?.estado, .erro)
        XCTAssertEqual(bloco?.valor, "27")
        let texto = "Sem conexão com a ponte. Mostrando a leitura de 22:40."
        XCTAssertEqual(bloco?.textoEstado, texto)
    }

    func testSensivelHidesValueUntilReveal() throws {
        let quadro = try PainelQuadro.decode(Self.sensivelSample)
        let saldo = quadro.aba("pessoal_sms")?.blocos.first { $0.id == "saldo" }
        let sms = quadro.aba("pessoal_sms")?.blocos.first { $0.id == "sms" }
        XCTAssertEqual(saldo?.sensivel, true)
        XCTAssertEqual(sms?.sensivel, false)
        XCTAssertEqual(saldo?.rotuloAcessivel(revelado: false), "Saldo pessoal, valor oculto")
        let aberto = saldo?.rotuloAcessivel(revelado: true) ?? ""
        XCTAssertTrue(aberto.contains("1280"))
        XCTAssertFalse(saldo?.rotuloAcessivel(revelado: false).contains("1280") == true)
    }

    func testExemploPreviewMatchesContract() {
        let quadro = PainelQuadro.exemplo
        XCTAssertEqual(quadro.origem, .v2)
        XCTAssertEqual(quadro.precisaDeVoce.first?.linha, "Pergunta do Siclo · há 6 min")
        let cards = quadro.aba("fabrica")?.blocos.first { $0.id == "cards_hoje" }
        XCTAssertEqual(cards?.valor, "27")
        XCTAssertEqual(cards?.horaFonte, "às 23:00")
        XCTAssertEqual(cards?.comparacao, "ontem 0 · última hora 2")
        let upa = quadro.aba("upa")?.blocos.first { $0.id == "atendimentos" }
        XCTAssertEqual(upa?.estado, .velho)
        XCTAssertEqual(upa?.valor, "14")
        XCTAssertEqual(upa?.textoEstado, "Dados de 11:23 (há 11 h)")
        let saldo = quadro.aba("pessoal_sms")?.blocos.first { $0.id == "saldo" }
        XCTAssertEqual(saldo?.sensivel, true)
        let oculto = saldo?.rotuloAcessivel(revelado: false) ?? ""
        XCTAssertFalse(oculto.contains("1280"))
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

    private static let v2OverLegacy = """
    {
      "versao": 1,
      "fabrica": { "resumo": { "fila_do_dono": 99 } },
      "perguntas": [{ "curta": "nao usar" }],
      "abas": {
        "fabrica": {
          "blocos": [{ "id": "cards_hoje", "titulo": "Errado", "valor": "1" }]
        }
      },
      "abas_v2": {
        "versao": 2,
        "gerado_em": "2026-12-16T23:04:00-03:00",
        "resumo_falado": "Responda a pergunta do Siclo.",
        "precisa_de_voce": [{
          "id": "1070",
          "tipo": "pergunta",
          "produto": "siclo",
          "resumo": "Pergunta do Siclo",
          "desde": "2026-12-16T22:58:00-03:00",
          "idade_s": 360
        }],
        "abas": [{
          "id": "fabrica",
          "blocos": [{
            "id": "cards_hoje",
            "titulo": "Cards integrados hoje",
            "valor": "27",
            "unidade": "cards",
            "comparacao": "ontem 0 · última hora 2",
            "fonte": "fab eventos",
            "fonte_em": "2026-12-16T23:00:00-03:00",
            "idade_s": 60,
            "estado": "ok"
          }]
        }]
      }
    }
    """.data(using: .utf8)!

    private static let abasOnly = """
    {
      "perguntas": [{ "curta": "nao usar" }],
      "fabrica": { "resumo": { "fila_do_dono": 99 } },
      "abas": {
        "fabrica": {
          "blocos": [{
            "id": "cards_hoje",
            "titulo": "Cards integrados hoje",
            "valor": "27",
            "idade_s": 30,
            "estado": "ok"
          }]
        },
        "pessoal": {
          "blocos": [{
            "id": "saldo",
            "titulo": "Saldo",
            "valor": "10",
            "sensivel": true,
            "idade_s": 10,
            "estado": "ok"
          }]
        },
        "sms": {
          "blocos": [{
            "id": "sms",
            "titulo": "SMS não lidos",
            "valor": "4",
            "idade_s": 10,
            "estado": "ok"
          }]
        },
        "upa": {
          "estado": "vazio",
          "blocos": [{
            "id": "upa",
            "titulo": "UPA",
            "estado": "vazio",
            "texto_estado": "Sem dados da UPA desde 12:50",
            "valor": ""
          }]
        }
      }
    }
    """.data(using: .utf8)!

    private static let velhoSample = """
    {
      "abas_v2": {
        "abas": [{
          "id": "upa",
          "blocos": [
            {
              "id": "a",
              "titulo": "Atendimentos",
              "valor": "14",
              "idade_s": 3601,
              "estado": "ok"
            },
            {
              "id": "b",
              "titulo": "Limite",
              "valor": "8",
              "idade_s": 3600,
              "estado": "ok"
            }
          ]
        }]
      }
    }
    """.data(using: .utf8)!

    private static let vazioSample = """
    {
      "abas_v2": {
        "abas": [{
          "id": "upa",
          "estado": "vazio",
          "blocos": [{
            "id": "u",
            "titulo": "UPA",
            "valor": "",
            "estado": "vazio",
            "texto_estado": "Sem dados da UPA desde 12:50",
            "idade_s": 99999
          }]
        }]
      }
    }
    """.data(using: .utf8)!

    private static let erroSample = """
    {
      "abas_v2": {
        "abas": [{
          "id": "fabrica",
          "estado": "erro",
          "blocos": [{
            "id": "g",
            "titulo": "Cards integrados hoje",
            "valor": "27",
            "estado": "erro",
            "texto_estado": "Sem conexão com a ponte. Mostrando a leitura de 22:40.",
            "idade_s": 10
          }]
        }]
      }
    }
    """.data(using: .utf8)!

    private static let sensivelSample = """
    {
      "abas_v2": {
        "abas": [{
          "id": "pessoal_sms",
          "blocos": [
            {
              "id": "saldo",
              "titulo": "Saldo pessoal",
              "valor": "1280",
              "unidade": "reais",
              "sensivel": true
            },
            {
              "id": "sms",
              "titulo": "SMS",
              "valor": "4",
              "sensivel": false
            }
          ]
        }]
      }
    }
    """.data(using: .utf8)!
}
