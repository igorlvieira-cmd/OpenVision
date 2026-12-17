// OpenVision - GlassesButtonTests.swift
// Jarvis off: short press wakes, double press toggles conversation, hold takes
// a photo. Jarvis on: short press and touchpad select open or close Jarvis.
// Hold still takes a photo. MWDATInputs is not linked into this test target.

import XCTest
@testable import OpenVision

final class GlassesButtonTests: XCTestCase {

    func testShortPressWakes() {
        XCTAssertEqual(GlassesButtonRouter.action(for: .shortPress), .wake)
    }

    func testDoublePressTogglesContinuousConversation() {
        XCTAssertEqual(
            GlassesButtonRouter.action(for: .doublePress),
            .toggleContinuousConversation
        )
    }

    func testHoldCapturesAPhoto() {
        XCTAssertEqual(GlassesButtonRouter.action(for: .hold), .capturePhoto)
    }

    func testJarvisShortPressTogglesConversation() {
        XCTAssertEqual(GlassesButtonRouter.gesture(for: .captureShort), .shortPress)
        XCTAssertEqual(
            GlassesButtonRouter.action(for: .shortPress, jarvisEnabled: true),
            .toggleJarvisConversation
        )
    }

    func testJarvisSelectTogglesConversation() {
        XCTAssertEqual(GlassesButtonRouter.gesture(for: .touchpadSelect), .touchpadSelect)
        XCTAssertEqual(
            GlassesButtonRouter.action(for: .touchpadSelect, jarvisEnabled: true),
            .toggleJarvisConversation
        )
    }

    func testHoldStillCapturesPhotoWhenJarvisOn() {
        XCTAssertEqual(GlassesButtonRouter.gesture(for: .captureHold), .hold)
        XCTAssertEqual(
            GlassesButtonRouter.action(for: .hold, jarvisEnabled: true),
            .capturePhoto
        )
    }

    func testSelectIgnoredWhenJarvisOff() {
        XCTAssertNil(GlassesButtonRouter.action(for: .touchpadSelect, jarvisEnabled: false))
    }

    func testNavBackDragAreNotGestures() {
        XCTAssertNil(GlassesButtonRouter.gesture(for: .touchpadNav))
        XCTAssertNil(GlassesButtonRouter.gesture(for: .touchpadBack))
        XCTAssertNil(GlassesButtonRouter.gesture(for: .touchpadDrag))
    }

    func testDoublePressStillTogglesWhenJarvisOn() {
        XCTAssertEqual(
            GlassesButtonRouter.action(for: .doublePress, jarvisEnabled: true),
            .toggleContinuousConversation
        )
    }

    func testActionButtonStaysWakeWhenJarvisOn() {
        XCTAssertEqual(GlassesButtonRouter.gesture(for: .actionButton), .actionPress)
        XCTAssertEqual(
            GlassesButtonRouter.action(for: .actionPress, jarvisEnabled: true),
            .wake
        )
    }

    func testRingKeepsLastFifty() {
        var ring = GlassesInputRing()
        for index in 0..<51 {
            ring.append(
                source: "captouch",
                type: "select",
                at: Date(timeIntervalSince1970: TimeInterval(index))
            )
        }
        XCTAssertEqual(ring.records.count, 50)
        XCTAssertEqual(ring.records.first?.at, Date(timeIntervalSince1970: 1))
        XCTAssertEqual(ring.records.last?.at, Date(timeIntervalSince1970: 50))
        XCTAssertEqual(ring.records.first?.source, "captouch")
        XCTAssertEqual(ring.records.last?.type, "select")
    }
}
