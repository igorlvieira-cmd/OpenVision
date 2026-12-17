// OpenVision - GlassesInputMap.swift
// DAT facts to assistant actions, plus the last 50 events for Glasses settings.
// The app cannot cancel system music on the touchpad or the system capture photo.

import Foundation

enum GlassesRawInput: Equatable, Sendable {
    case captureShort
    case captureDouble
    case captureHold
    case actionButton
    case touchpadSelect
    case touchpadNav
    case touchpadBack
    case touchpadDrag
}

enum GlassesButtonGesture: Equatable, Sendable {
    case shortPress
    case doublePress
    case hold
    case touchpadSelect
    case actionPress
}

enum GlassesButtonAction: Equatable, Sendable {
    case wake
    case toggleContinuousConversation
    case toggleJarvisConversation
    case capturePhoto
}

enum GlassesButtonRouter {
    static func gesture(for raw: GlassesRawInput) -> GlassesButtonGesture? {
        switch raw {
        case .captureShort:
            return .shortPress
        case .captureDouble:
            return .doublePress
        case .captureHold:
            return .hold
        case .actionButton:
            return .actionPress
        case .touchpadSelect:
            return .touchpadSelect
        case .touchpadNav, .touchpadBack, .touchpadDrag:
            return nil
        }
    }

    static func action(
        for gesture: GlassesButtonGesture,
        jarvisEnabled: Bool = false
    ) -> GlassesButtonAction? {
        switch gesture {
        case .shortPress:
            if jarvisEnabled { return .toggleJarvisConversation }
            return .wake
        case .doublePress:
            return .toggleContinuousConversation
        case .hold:
            return .capturePhoto
        case .touchpadSelect:
            if jarvisEnabled { return .toggleJarvisConversation }
            return nil
        case .actionPress:
            return .wake
        }
    }
}

struct GlassesInputRecord: Equatable, Identifiable, Sendable {
    var id: Int
    var source: String
    var type: String
    var at: Date
}

struct GlassesInputRing: Equatable, Sendable {
    static let capacity = 50
    private(set) var records: [GlassesInputRecord] = []
    private var nextID = 0

    mutating func append(source: String, type: String, at: Date) {
        let record = GlassesInputRecord(id: nextID, source: source, type: type, at: at)
        nextID += 1
        records.append(record)
        let extra = records.count - Self.capacity
        if extra > 0 {
            records.removeFirst(extra)
        }
    }
}
