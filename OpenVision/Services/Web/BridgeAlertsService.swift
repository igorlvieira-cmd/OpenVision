// OpenVision - BridgeAlertsService.swift
// Client for the ponte bridge backend's proactive-alert queue.
//
// The bridge (the OpenAI-compatible backend the wearer configured) also keeps a queue of
// proactive alerts: short spoken summaries pushed when something escalates to the agent
// and the full answer goes to WhatsApp. The endpoints live at the ROOT of the same host
// as the configured OpenAI base URL (which itself ends in /v1) and take the same Bearer
// token, so there is no separate configuration:
//
//   GET  /alerts       -> {"alerts": [{"id", "ts", "text", "priority"}, ...]} (undelivered)
//   POST /alerts/ack   {"ids": [...]} -> marks them delivered
//
// VoiceAgentViewModel polls this while a session is active and speaks each new alert.

import Foundation

/// One undelivered alert from the bridge backend's /alerts queue.
struct BridgeAlert: Decodable {
    let id: String
    let ts: String
    let text: String
    let priority: String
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
