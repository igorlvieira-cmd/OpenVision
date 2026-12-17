// OpenVision - WakeWordReactivationLog.swift
// Count of times the wake-word mic was brought back, so background keep-alive
// can be measured in Glasses settings and in Voice settings.

import Foundation

struct WakeWordReactivationState: Equatable {
    var count: Int = 0
    var lastReason: String = ""

    mutating func record(_ reason: String) {
        count += 1
        lastReason = reason
    }

    var debugLine: String {
        if count == 0 { return "Jarvis no fundo: nenhuma reativação ainda" }
        return "Jarvis no fundo: \(count) reativações · último: \(lastReason)"
    }
}

@MainActor
final class WakeWordReactivationLog: ObservableObject {
    static let shared = WakeWordReactivationLog()

    @Published private(set) var state: WakeWordReactivationState

    private static let countKey = "wake.reactivation.count"
    private static let reasonKey = "wake.reactivation.last"

    private init() {
        let count = UserDefaults.standard.integer(forKey: Self.countKey)
        let reason = UserDefaults.standard.string(forKey: Self.reasonKey) ?? ""
        state = WakeWordReactivationState(count: count, lastReason: reason)
    }

    func record(_ reason: String) {
        state.record(reason)
        UserDefaults.standard.set(state.count, forKey: Self.countKey)
        UserDefaults.standard.set(reason, forKey: Self.reasonKey)
        print("[WakeWord] \(state.debugLine)")
    }

    var debugLine: String { state.debugLine }
}
