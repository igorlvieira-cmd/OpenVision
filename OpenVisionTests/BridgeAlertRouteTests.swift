// OpenVision - BridgeAlertRouteTests.swift
// Bridge alerts speak only on the glasses. Any other output is a silent banner.

import AVFoundation
import XCTest
@testable import OpenVision

final class BridgeAlertRouteTests: XCTestCase {

    func testGlassesRouteSpeaks() {
        for port in [AVAudioSession.Port.bluetoothHFP, .bluetoothA2DP] {
            let delivery = BridgeAlertRoute.delivery(outputPorts: [port])
            XCTAssertEqual(delivery, .speakOnGlasses)
            XCTAssertTrue(delivery.playsTTS)
        }
    }

    func testPhoneSpeakerReceiverAndNoneAreSilentBanners() {
        let cases: [[AVAudioSession.Port]] = [[.builtInSpeaker], [.builtInReceiver], []]
        for ports in cases {
            let delivery = BridgeAlertRoute.delivery(outputPorts: ports)
            XCTAssertEqual(delivery, .silentBanner)
            XCTAssertFalse(delivery.playsTTS)
        }
    }
}
