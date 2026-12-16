// OpenVision - JarvisGlassesTests.swift
// The glasses Jarvis stays off, keeps the ponte as the default, and only runs safe phone actions.

import XCTest
@testable import OpenVision

final class JarvisGlassesTests: XCTestCase {

    func testRouteStaysOnTheBridgeUntilJarvisIsOn() {
        var settings = AppSettings()
        settings.openAIBaseURL = "https://ponte.exemplo/v1"
        settings.openAIAPIKey = "ponte-token"
        settings.jarvisBaseURL = "https://jarvis.exemplo"
        settings.jarvisToken = "jarvis-token"
        XCTAssertFalse(settings.jarvisEnabled)
        XCTAssertEqual(JarvisRoute.baseURL(settings), "https://ponte.exemplo/v1")
        XCTAssertEqual(JarvisRoute.token(settings), "ponte-token")
        XCTAssertFalse(JarvisRoute.sendsMicDuringPlayback(settings))

        settings.jarvisEnabled = true
        XCTAssertEqual(JarvisRoute.baseURL(settings), "https://jarvis.exemplo")
        XCTAssertEqual(JarvisRoute.token(settings), "jarvis-token")
        XCTAssertTrue(JarvisRoute.sendsMicDuringPlayback(settings))
        XCTAssertTrue(settings.isJarvisConfigured)
    }

    func testJarvisTokenIsKeptOutOfTheSettingsFile() throws {
        XCTAssertTrue(SettingsSecrets.fields.contains { $0.account == "jarvisToken" })
        var settings = AppSettings()
        settings.jarvisToken = "segredo-do-jarvis"
        settings.jarvisBaseURL = "https://jarvis.exemplo"
        let json = String(decoding: try JSONEncoder().encode(SettingsSecrets.forFile(settings, keepInFile: [])), as: UTF8.self)
        XCTAssertFalse(json.contains("segredo-do-jarvis"))
        XCTAssertTrue(json.contains("jarvis.exemplo"))
    }

    func testVisionShrinksAndWaitsASecond() {
        let size = JarvisVision.targetSize(width: 1024, height: 768)
        XCTAssertEqual(size.width, 512)
        XCTAssertEqual(size.height, 384)
        XCTAssertEqual(JarvisVision.targetSize(width: 320, height: 240), CGSize(width: 320, height: 240))
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertFalse(JarvisVision.shouldSend(now: now.addingTimeInterval(0.4), last: now))
        XCTAssertTrue(JarvisVision.shouldSend(now: now.addingTimeInterval(1), last: now))
        XCTAssertTrue(JarvisVision.costNote.contains("cota"))
        XCTAssertTrue(JarvisVision.costNote.contains("1 foto por segundo"))
    }

    func testPhoneActionsThatSendOrCallNeedConfirmation() {
        XCTAssertEqual(JarvisPhoneSafety.decide("open_url"), .run)
        XCTAssertEqual(JarvisPhoneSafety.decide("open_app"), .run)
        XCTAssertEqual(JarvisPhoneSafety.decide("navigate"), .run)
        XCTAssertEqual(JarvisPhoneSafety.decide("reminder"), .run)
        XCTAssertEqual(JarvisPhoneSafety.decide("read_clipboard"), .run)
        XCTAssertEqual(JarvisPhoneSafety.decide("message"), .confirm)
        XCTAssertEqual(JarvisPhoneSafety.decide("call"), .confirm)
        if case .refuse = JarvisPhoneSafety.decide("flashlight") {
        } else {
            XCTFail("lanterna não entra")
        }
    }

    func testPlannerBuildsSafeLinksAndDropsScriptURLs() {
        let page = JarvisPhoneRequest(json: ["id": "1", "action": "open_url", "value": "https://exemplo.com/a"])
        XCTAssertEqual(JarvisPhonePlanner.link(for: page!)?.absoluteString, "https://exemplo.com/a")
        let script = JarvisPhoneRequest(json: ["id": "2", "action": "open_url", "value": "javascript:alert(1)"])
        XCTAssertNil(JarvisPhonePlanner.link(for: script!))
        let maps = JarvisPhoneRequest(json: ["id": "3", "action": "navigate", "target": "Hospital São Lucas"])
        XCTAssertTrue(JarvisPhonePlanner.link(for: maps!)?.absoluteString.contains("daddr=") ?? false)
        let call = JarvisPhoneRequest(json: ["id": "4", "action": "call", "target": "+55 11 99999-0000"])
        XCTAssertEqual(JarvisPhonePlanner.link(for: call!)?.absoluteString, "tel:+5511999990000")
    }

    func testTaskAndCardDecode() {
        let task = JarvisTask(json: [
            "type": "jarvis.task", "id": "t1", "tarefa": "revisar", "destino": "Muse",
            "status": "concluida", "resultado": "feito",
        ])
        XCTAssertEqual(task?.destino, "Muse")
        XCTAssertEqual(task?.resultado, "feito")
        let card = JarvisCard(json: ["type": "jarvis.card", "kind": "fabrica", "summary": "pecas 12"])
        XCTAssertEqual(card?.summary, "pecas 12")
        XCTAssertNil(JarvisCard(json: ["type": "jarvis.card"]))
    }

    @MainActor
    func testSessionStoreKeepsTheLatestTask() {
        let store = JarvisSessionStore()
        store.upsert(task: JarvisTask(json: ["id": "t1", "tarefa": "revisar", "destino": "Grok", "status": "aceita"])!)
        store.upsert(task: JarvisTask(json: ["id": "t1", "tarefa": "revisar", "destino": "Grok", "status": "concluida", "resultado": "ok"])!)
        XCTAssertEqual(store.tasks.count, 1)
        XCTAssertEqual(store.tasks[0].resultado, "ok")
        store.setUserDraft("bom")
        store.setUserDraft("bom dia")
        XCTAssertEqual(store.lines.count, 1)
        store.commitUser("bom dia")
        XCTAssertFalse(store.lines[0].draft)
        store.appendAssistant("Olá")
        store.appendAssistant(" Igor")
        XCTAssertEqual(store.lines[1].texto, "Olá Igor")
    }
}
