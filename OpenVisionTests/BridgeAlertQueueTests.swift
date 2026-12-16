// OpenVision - BridgeAlertQueueTests.swift
// Alert playback must stay in order and must not replace speech already in progress.

import XCTest
@testable import OpenVision

final class BridgeAlertQueueTests: XCTestCase {

    func testEnqueueStartsOnlyTheFirstItem() {
        var queue = BridgeAlertSpeechQueue()
        let started = queue.enqueue([
            BridgeAlertSpeechItem(id: "a", spokenText: "first"),
            BridgeAlertSpeechItem(id: "b", spokenText: "second")
        ])
        XCTAssertEqual(started?.id, "a")
        XCTAssertEqual(queue.current?.id, "a")
        XCTAssertEqual(queue.pending.map(\.id), ["b"])
    }

    func testEnqueueWhileSpeakingDoesNotReplaceOrStartTheNext() {
        var queue = BridgeAlertSpeechQueue()
        _ = queue.enqueue([BridgeAlertSpeechItem(id: "a", spokenText: "first")])
        let started = queue.enqueue([
            BridgeAlertSpeechItem(id: "b", spokenText: "second"),
            BridgeAlertSpeechItem(id: "c", spokenText: "third")
        ])
        XCTAssertNil(started)
        XCTAssertEqual(queue.current?.id, "a")
        XCTAssertEqual(queue.current?.spokenText, "first")
        XCTAssertEqual(queue.pending.map(\.id), ["b", "c"])
    }

    func testFinishedCurrentAdvancesInOrder() {
        var queue = BridgeAlertSpeechQueue()
        _ = queue.enqueue([
            BridgeAlertSpeechItem(id: "a", spokenText: "first"),
            BridgeAlertSpeechItem(id: "b", spokenText: "second"),
            BridgeAlertSpeechItem(id: "c", spokenText: "third")
        ])
        let second = queue.finishedCurrent()
        XCTAssertEqual(second?.id, "b")
        let third = queue.finishedCurrent()
        XCTAssertEqual(third?.id, "c")
        XCTAssertNil(queue.finishedCurrent())
        XCTAssertNil(queue.current)
        XCTAssertTrue(queue.pending.isEmpty)
    }

    func testInterruptDropsCurrentAndDoesNotStartTheNext() {
        var queue = BridgeAlertSpeechQueue()
        _ = queue.enqueue([
            BridgeAlertSpeechItem(id: "a", spokenText: "first"),
            BridgeAlertSpeechItem(id: "b", spokenText: "second")
        ])
        queue.interrupt()
        XCTAssertNil(queue.current)
        XCTAssertEqual(queue.pending.map(\.id), ["b"])
    }

    func testDuplicateIdIsNotQueuedTwice() {
        var queue = BridgeAlertSpeechQueue()
        _ = queue.enqueue([BridgeAlertSpeechItem(id: "a", spokenText: "first")])
        _ = queue.enqueue([
            BridgeAlertSpeechItem(id: "a", spokenText: "first again"),
            BridgeAlertSpeechItem(id: "b", spokenText: "second"),
            BridgeAlertSpeechItem(id: "b", spokenText: "second again")
        ])
        XCTAssertEqual(queue.current?.spokenText, "first")
        XCTAssertEqual(queue.pending.map(\.id), ["b"])
    }

    func testAlertAndDecisionSpeakTheSummary() {
        let alert = BridgeAlert(id: "1", ts: "t", text: "resumo", priority: "high", kind: "alert", fullText: "texto longo")
        let decision = BridgeAlert(id: "2", ts: "t", text: "decisão curta", priority: "high", kind: "decision", fullText: "decisão inteira")
        XCTAssertEqual(alert.spokenText, "resumo")
        XCTAssertEqual(decision.spokenText, "decisão curta")
    }

    func testAnswerSpeaksFullTextAndFallsBackToText() {
        let withFull = BridgeAlert(id: "1", ts: "t", text: "resumo", priority: "low", kind: "answer", fullText: "resposta completa que não pode ser cortada")
        let withoutFull = BridgeAlert(id: "2", ts: "t", text: "resposta inteira", priority: "low", kind: "answer")
        XCTAssertEqual(withFull.spokenText, "resposta completa que não pode ser cortada")
        XCTAssertEqual(withoutFull.spokenText, "resposta inteira")
    }

    func testMissingKindSpeaksText() {
        let legacy = BridgeAlert(id: "1", ts: "t", text: "como antes", priority: "normal")
        XCTAssertEqual(legacy.spokenText, "como antes")
    }

    func testDecodeOmitsKindAndFullText() throws {
        let json = #"{"id":"1","ts":"t","text":"oi","priority":"normal"}"#.data(using: .utf8)!
        let alert = try JSONDecoder().decode(BridgeAlert.self, from: json)
        XCTAssertNil(alert.kind)
        XCTAssertNil(alert.fullText)
        XCTAssertEqual(alert.spokenText, "oi")
    }

    func testDecodeAnswerPrefersFullText() throws {
        let json = #"{"id":"1","ts":"t","text":"curto","priority":"normal","kind":"answer","full_text":"inteiro"}"#.data(using: .utf8)!
        let alert = try JSONDecoder().decode(BridgeAlert.self, from: json)
        XCTAssertEqual(alert.kind, "answer")
        XCTAssertEqual(alert.spokenText, "inteiro")
    }
}
