// OpenVision - BridgeAlertsService.swift
// Client for the ponte bridge backend's proactive-alert queue.
//
// The bridge (the OpenAI-compatible backend the wearer configured) also keeps a queue of
// proactive alerts: short spoken summaries pushed when something escalates to the agent
// and the full answer goes to WhatsApp. The endpoints live at the ROOT of the same host
// as the configured OpenAI base URL (which itself ends in /v1) and take the same Bearer
// token, so there is no separate configuration:
//
//   GET  /alerts       -> {"alerts": [{"id", "ts", "text", "priority", "kind"?, "full_text"?}, ...]}
//   POST /alerts/ack   {"ids": [...]} -> marks them delivered
//
// VoiceAgentViewModel polls this while a session is active and speaks each new alert.

import AVFoundation
import Foundation
import UserNotifications

/// One undelivered alert from the bridge backend's /alerts queue.
///
/// `kind` and `full_text` are optional so older bridge payloads still decode.
/// `alert` and `decision` (and a missing kind) are spoken from `text`, which the
/// server sends as a short summary. `answer` is spoken in full: `full_text` when
/// the server sent it, otherwise `text`. Nothing here truncates the string.
struct BridgeAlert: Decodable, Equatable {
    let id: String
    let ts: String
    let text: String
    let priority: String
    let kind: String?
    let fullText: String?

    enum CodingKeys: String, CodingKey {
        case id, ts, text, priority, kind
        case fullText = "full_text"
    }

    init(id: String, ts: String, text: String, priority: String, kind: String? = nil, fullText: String? = nil) {
        self.id = id
        self.ts = ts
        self.text = text
        self.priority = priority
        self.kind = kind
        self.fullText = fullText
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        ts = try container.decode(String.self, forKey: .ts)
        text = try container.decode(String.self, forKey: .text)
        priority = try container.decode(String.self, forKey: .priority)
        kind = try container.decodeIfPresent(String.self, forKey: .kind)
        fullText = try container.decodeIfPresent(String.self, forKey: .fullText)
    }

    /// The words to speak for this alert. Never shortened.
    var spokenText: String {
        let summary = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = fullText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch kind?.lowercased() {
        case "answer":
            return full.isEmpty ? summary : full
        case "alert", "decision", nil, "":
            return summary
        default:
            return summary
        }
    }
}

/// One alert waiting to be spoken, in arrival order.
struct BridgeAlertSpeechItem: Equatable {
    let id: String
    let spokenText: String
}

/// Sequential alert playback. A new item never replaces the one already speaking.
/// `interrupt()` (the glasses short press, or an explicit stop) drops only the
/// current item and does not start the next one.
struct BridgeAlertSpeechQueue: Equatable {
    private(set) var pending: [BridgeAlertSpeechItem] = []
    private(set) var current: BridgeAlertSpeechItem?

    /// Appends items that are not already pending or current. Returns the item to
    /// start when the queue was idle, otherwise nil (the current item keeps playing).
    @discardableResult
    mutating func enqueue(_ items: [BridgeAlertSpeechItem]) -> BridgeAlertSpeechItem? {
        for item in items {
            let spoken = item.spokenText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !spoken.isEmpty else { continue }
            if current?.id == item.id { continue }
            if pending.contains(where: { $0.id == item.id }) { continue }
            pending.append(BridgeAlertSpeechItem(id: item.id, spokenText: spoken))
        }
        return startIfIdle()
    }

    /// The current item finished on its own. Starts the next one, in order.
    @discardableResult
    mutating func finishedCurrent() -> BridgeAlertSpeechItem? {
        current = nil
        return startIfIdle()
    }

    /// The wearer cut the current speech. Queued items stay put and do not start.
    mutating func interrupt() {
        current = nil
    }

    private mutating func startIfIdle() -> BridgeAlertSpeechItem? {
        guard current == nil, !pending.isEmpty else { return nil }
        current = pending.removeFirst()
        return current
    }
}

enum BridgeAlertDelivery: Equatable {
    case speakOnGlasses
    case silentBanner

    var playsTTS: Bool {
        switch self {
        case .speakOnGlasses:
            return true
        case .silentBanner:
            return false
        }
    }
}

enum BridgeAlertRoute {
    static func delivery(outputPorts: [AVAudioSession.Port]) -> BridgeAlertDelivery {
        let onGlasses = outputPorts.contains { $0 == .bluetoothHFP || $0 == .bluetoothA2DP }
        return onGlasses ? .speakOnGlasses : .silentBanner
    }
}

enum BridgeAlertSilentBanner {
    static let identifierPrefix = "bridge-alert-"

    static func post(id: String, text: String) async {
        guard await NativeToolSupport.ensureNotificationAuth() else { return }
        let content = UNMutableNotificationContent()
        content.title = "Grok"
        content.body = text
        let request = UNNotificationRequest(
            identifier: identifierPrefix + id,
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }
}

enum BridgeAlertsService {

    private struct AlertsResponse: Decodable {
        let alerts: [BridgeAlert]
    }

    /// The alerts endpoints sit at the host root, not under the base URL's /v1 path:
    /// keep scheme/host/port from the configured base URL and replace the path.
    private static func endpoint(baseURL: String, path: String) -> URL? {
        guard var comps = URLComponents(string: baseURL) else { return nil }
        comps.path = path
        comps.query = nil
        comps.fragment = nil
        return comps.url
    }

    /// Undelivered alerts, oldest first. Any failure (host without the bridge, bad token,
    /// offline) yields an empty list: polling must never surface an error to the wearer.
    static func fetchPending(baseURL: String, apiKey: String) async -> [BridgeAlert] {
        guard let url = endpoint(baseURL: baseURL, path: "/alerts") else { return [] }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(AlertsResponse.self, from: data)
        else { return [] }
        return decoded.alerts
    }

    /// Mark one alert delivered so the queue stops returning it.
    static func acknowledge(baseURL: String, apiKey: String, id: String) async {
        guard let url = endpoint(baseURL: baseURL, path: "/alerts/ack") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["ids": [id]])
        request.timeoutInterval = 10
        _ = try? await URLSession.shared.data(for: request)
    }
}
