// OpenVision - PushRegistration.swift
// Registers this install with APNs and tells the bridge which token to use.
// The Auth Key (.p8) stays on the bridge server. This app only sends the device token.

import Foundation
import UIKit
import UserNotifications

enum PushAmbiente {
    /// `development` entitlement talks to the APNs sandbox. `production` (TestFlight
    /// and the App Store) talks to production APNs.
    static func wireValue(apsEnvironment: String) -> String {
        apsEnvironment == "development" ? "sandbox" : "production"
    }

    static var current: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "APSAmbiente") as? String ?? "production"
        return wireValue(apsEnvironment: raw)
    }
}

enum PushRegistrar {
    static func url(baseURL: String) -> URL? {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var comps = URLComponents(string: trimmed) else { return nil }
        comps.path = "/push/registrar"
        comps.query = nil
        comps.fragment = nil
        return comps.url
    }

    static func hex(_ token: Data) -> String {
        token.map { String(format: "%02x", $0) }.joined()
    }

    static func body(tokenHex: String, ambiente: String, bundle: String, appVersao: String) -> [String: String] {
        [
            "token": tokenHex,
            "ambiente": ambiente,
            "bundle": bundle,
            "app_versao": appVersao
        ]
    }

    static var appVersao: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        if version.isEmpty { return build }
        if build.isEmpty { return version }
        return "\(version) (\(build))"
    }
}

enum BridgePushPayload {
    static func alertID(in userInfo: [AnyHashable: Any]) -> String? {
        if let text = userInfo["alert_id"] as? String, !text.isEmpty { return text }
        if let number = userInfo["alert_id"] as? Int { return String(number) }
        if let number = userInfo["alert_id"] as? NSNumber { return number.stringValue }
        return nil
    }

    static func isContentAvailable(_ userInfo: [AnyHashable: Any]) -> Bool {
        guard let aps = userInfo["aps"] as? [String: Any] else { return false }
        if let flag = aps["content-available"] as? Int { return flag == 1 }
        if let flag = aps["content-available"] as? NSNumber { return flag.intValue == 1 }
        return false
    }
}

@MainActor
final class PushRegistration {
    static let shared = PushRegistration()

    private init() {}

    private static let tokenKey = "push.deviceToken.hex"

    /// Ask for alert + sound, then register with APNs. Called on every launch.
    /// A token we already have is posted again immediately; the APNs callback posts the new one.
    func registerOnLaunch() {
        if let saved = UserDefaults.standard.string(forKey: Self.tokenKey), !saved.isEmpty {
            Task { await self.upload(tokenHex: saved) }
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                print("[Push] autorização: \(error.localizedDescription)")
            }
            guard granted else {
                print("[Push] notificações não autorizadas")
                return
            }
            DispatchQueue.main.async {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    func didRegister(deviceToken: Data) {
        let hex = PushRegistrar.hex(deviceToken)
        UserDefaults.standard.set(hex, forKey: Self.tokenKey)
        print("[Push] token \(hex.prefix(8))… ambiente \(PushAmbiente.current)")
        Task { await self.upload(tokenHex: hex) }
    }

    private func upload(tokenHex: String) async {
        let settings = SettingsManager.shared.settings
        guard settings.isOpenAIAPIAvailable else {
            print("[Push] sem token da ponte — registro adiado")
            return
        }
        guard let url = PushRegistrar.url(baseURL: settings.openAIBaseURL) else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(settings.openAIAPIKey)", forHTTPHeaderField: "Authorization")
        let payload = PushRegistrar.body(
            tokenHex: tokenHex,
            ambiente: PushAmbiente.current,
            bundle: Bundle.main.bundleIdentifier ?? "",
            appVersao: PushRegistrar.appVersao
        )
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        request.timeoutInterval = 15
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            print("[Push] POST /push/registrar -> \(code)")
        } catch {
            print("[Push] POST /push/registrar falhou: \(error.localizedDescription)")
        }
    }
}
