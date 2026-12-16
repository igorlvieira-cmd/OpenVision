// OpenVision - GlassesButtonTests.swift
// The capture-button contract: short press wakes, double press toggles the
// audio conversation, hold takes a photo. MWDATInputs is not linked into this
// test target; the router is the app-side mapping those SDK events feed.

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
}
