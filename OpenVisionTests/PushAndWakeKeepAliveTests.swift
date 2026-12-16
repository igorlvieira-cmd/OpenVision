// OpenVision - PushAndWakeKeepAliveTests.swift
// Push registration payload and the wake-word reactivation counter.

import XCTest
@testable import OpenVision

final class PushAndWakeKeepAliveTests: XCTestCase {

    func testSandboxVersusProduction() {
        XCTAssertEqual(PushAmbiente.wireValue(apsEnvironment: "development"), "sandbox")
        XCTAssertEqual(PushAmbiente.wireValue(apsEnvironment: "production"), "production")
        XCTAssertEqual(PushAmbiente.wireValue(apsEnvironment: ""), "production")
    }

    func testRegistrarURLStripsV1() {
        let url = PushRegistrar.url(baseURL: "https://ponte.caedr.ai/v1")
        XCTAssertEqual(url?.absoluteString, "https://ponte.caedr.ai/push/registrar")
    }

    func testRegistrarBody() {
        let body = PushRegistrar.body(
            tokenHex: "abcd",
            ambiente: "production",
            bundle: "ai.caedr.openvision",
            appVersao: "2.15.0 (16)"
        )
        XCTAssertEqual(body["token"], "abcd")
        XCTAssertEqual(body["ambiente"], "production")
        XCTAssertEqual(body["bundle"], "ai.caedr.openvision")
        XCTAssertEqual(body["app_versao"], "2.15.0 (16)")
    }

    func testTokenHex() {
        XCTAssertEqual(PushRegistrar.hex(Data([0x0a, 0xff])), "0aff")
    }

    func testAlertIDFromPush() {
        XCTAssertEqual(BridgePushPayload.alertID(in: ["alert_id": "abc"]), "abc")
        XCTAssertEqual(BridgePushPayload.alertID(in: ["alert_id": 42]), "42")
        XCTAssertNil(BridgePushPayload.alertID(in: ["aps": ["alert": "oi"]]))
        XCTAssertTrue(BridgePushPayload.isContentAvailable(["aps": ["content-available": 1]]))
        XCTAssertFalse(BridgePushPayload.isContentAvailable(["aps": ["alert": "oi"]]))
    }

    func testReactivationCounter() {
        var state = WakeWordReactivationState()
        XCTAssertEqual(state.debugLine, "hey Muse no fundo: nenhuma reativação ainda")
        state.record("interrupção encerrada")
        state.record("rota Bluetooth")
        XCTAssertEqual(state.count, 2)
        XCTAssertEqual(state.lastReason, "rota Bluetooth")
        XCTAssertEqual(state.debugLine, "hey Muse no fundo: 2 reativações · último: rota Bluetooth")
    }
}
