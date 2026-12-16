// OpenVision - JarvisGlasses.swift
// Routing, barge-in, vision budget, phone-action safety, and the live session list
// for the glasses Jarvis. New copy the wearer sees is in Brazilian Portuguese.

import Foundation
import UIKit

enum JarvisRoute {
    static func baseURL(_ settings: AppSettings) -> String {
        if settings.jarvisEnabled { return settings.jarvisBaseURL }
        return settings.openAIBaseURL
    }

    static func token(_ settings: AppSettings) -> String {
        if settings.jarvisEnabled { return settings.jarvisToken }
        return settings.openAIAPIKey
    }

    /// Mic audio keeps flowing while Jarvis is speaking, so a word from Igor cuts the reply.
    static func sendsMicDuringPlayback(_ settings: AppSettings) -> Bool {
        settings.jarvisEnabled
    }
}

enum JarvisVision {
    static let maxEdge: CGFloat = 512
    static let minInterval: TimeInterval = 1
    static let costNote = "A câmera dos óculos, quando ligada no Jarvis, manda no máximo 1 foto por segundo, já reduzida. Cada foto gasta cota do Gemini."

    static func targetSize(width: CGFloat, height: CGFloat, maxEdge: CGFloat = JarvisVision.maxEdge) -> CGSize {
        let longest = max(width, height)
        guard longest > maxEdge, longest > 0, width > 0, height > 0 else {
            return CGSize(width: max(width, 0), height: max(height, 0))
        }
        let scale = maxEdge / longest
        return CGSize(width: (width * scale).rounded(.down), height: (height * scale).rounded(.down))
    }

    static func shouldSend(now: Date, last: Date, minInterval: TimeInterval = JarvisVision.minInterval) -> Bool {
        now.timeIntervalSince(last) >= minInterval
    }

    @MainActor
    static func jpegDownscaled(_ data: Data, maxEdge: CGFloat = JarvisVision.maxEdge, quality: CGFloat = 0.5) -> Data {
        guard !data.isEmpty, let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else {
            return data
        }
        let size = targetSize(width: image.size.width, height: image.size.height, maxEdge: maxEdge)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let scaled = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return scaled.jpegData(compressionQuality: quality) ?? data
    }
}

enum JarvisPhoneSafety {
    enum Decision: Equatable {
        case run
        case confirm
        case refuse(String)
    }

    static let refusal = "Essa ação não está disponível nos óculos. Posso abrir um app, um link, a navegação, um lembrete ou ler a área de transferência."

    static func decide(_ action: String) -> Decision {
        switch action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "open_app", "open_url", "navigate", "reminder", "read_clipboard":
            return .run
        case "message", "call":
            return .confirm
        default:
            return .refuse(refusal)
        }
    }
}

struct JarvisPhoneRequest: Equatable, Sendable {
    var id: String
    var action: String
    var value: String
    var target: String
    var text: String

    init?(json: [String: Any]) {
        guard let id = json["id"] as? String, !id.isEmpty else { return nil }
        self.id = id
        action = json["action"] as? String ?? ""
        value = json["value"] as? String ?? ""
        target = json["target"] as? String ?? ""
        text = json["text"] as? String ?? ""
    }
}

enum JarvisPhonePlanner {
    static func link(for request: JarvisPhoneRequest) -> URL? {
        switch request.action {
        case "open_url":
            guard let url = URL(string: request.value),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { return nil }
            return url
        case "navigate":
            let dest = request.target.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            guard !dest.isEmpty else { return nil }
            return URL(string: "http://maps.apple.com/?daddr=\(dest)")
        case "open_app":
            return appLink(request.target)
        case "message":
            let who = request.target.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let body = (request.text.isEmpty ? request.value : request.text)
                .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            return URL(string: "sms:\(who)?body=\(body)")
        case "call":
            let digits = request.target.filter { $0.isNumber || $0 == "+" }
            guard !digits.isEmpty else { return nil }
            return URL(string: "tel:\(digits)")
        default:
            return nil
        }
    }

    private static func appLink(_ name: String) -> URL? {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let schemes = [
            "mapas": "maps://",
            "maps": "maps://",
            "safari": "https://www.apple.com",
            "ajustes": "app-settings:",
            "settings": "app-settings:",
            "câmera": "camera://",
            "camera": "camera://",
            "fotos": "photos-redirect://",
            "photos": "photos-redirect://",
        ]
        if let known = schemes[key] { return URL(string: known) }
        let scheme = key.replacingOccurrences(of: " ", with: "")
        guard !scheme.isEmpty else { return nil }
        return URL(string: "\(scheme)://")
    }
}

struct JarvisLine: Equatable, Identifiable {
    var id: String
    var papel: String
    var texto: String
    var draft: Bool
}

struct JarvisTask: Equatable, Identifiable {
    var id: String
    var tarefa: String
    var destino: String
    var status: String
    var resultado: String

    init?(json: [String: Any]) {
        guard let id = json["id"] as? String, !id.isEmpty else { return nil }
        self.id = id
        tarefa = json["tarefa"] as? String ?? ""
        destino = json["destino"] as? String ?? ""
        status = json["status"] as? String ?? ""
        resultado = json["resultado"] as? String ?? ""
    }
}

struct JarvisCard: Equatable, Identifiable {
    var id: String
    var kind: String
    var summary: String

    init?(json: [String: Any]) {
        guard (json["type"] as? String) == "jarvis.card" || json["kind"] != nil else { return nil }
        kind = json["kind"] as? String ?? ""
        summary = json["summary"] as? String ?? ""
        guard !kind.isEmpty || !summary.isEmpty else { return nil }
        id = UUID().uuidString
    }
}

@MainActor
final class JarvisSessionStore: ObservableObject {
    static let shared = JarvisSessionStore()

    @Published var lines: [JarvisLine] = []
    @Published var tasks: [JarvisTask] = []
    @Published var cards: [JarvisCard] = []
    @Published var pendingPhone: JarvisPhoneRequest?

    func setUserDraft(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if let index = lines.lastIndex(where: { $0.papel == "usuario" && $0.draft }) {
            lines[index].texto = clean
        } else {
            lines.append(JarvisLine(id: UUID().uuidString, papel: "usuario", texto: clean, draft: true))
        }
    }

    func commitUser(_ text: String) {
        setUserDraft(text)
        if let index = lines.lastIndex(where: { $0.papel == "usuario" && $0.draft }) {
            lines[index].draft = false
        }
    }

    func appendAssistant(_ fragment: String) {
        guard !fragment.isEmpty else { return }
        if let index = lines.lastIndex(where: { $0.papel == "jarvis" && $0.draft }) {
            lines[index].texto += fragment
        } else {
            lines.append(JarvisLine(id: UUID().uuidString, papel: "jarvis", texto: fragment, draft: true))
        }
    }

    func finishAssistant() {
        if let index = lines.lastIndex(where: { $0.papel == "jarvis" && $0.draft }) {
            lines[index].draft = false
        }
    }

    func upsert(task: JarvisTask) {
        if let index = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[index] = task
        } else {
            tasks.append(task)
        }
    }

    func add(card: JarvisCard) {
        cards.append(card)
    }
}

@MainActor
enum JarvisPhoneRunner {
    static var openLink: @MainActor (URL) -> Void = { url in
        UIApplication.shared.open(url)
    }
    static var readClipboard: @MainActor () -> String = {
        UIPasteboard.general.string ?? ""
    }
    static var addReminder: @MainActor (String) async -> String = { title in
        let args: [String: Any] = ["title": title]
        return (try? await ReminderTool().execute(args: args)) ?? "Não consegui criar o lembrete."
    }

    static func perform(_ request: JarvisPhoneRequest) async -> String {
        switch request.action {
        case "read_clipboard":
            let text = readClipboard()
            return text.isEmpty ? "A área de transferência está vazia." : "Na área de transferência: \(text)"
        case "reminder":
            let title = request.text.isEmpty ? request.value : request.text
            guard !title.isEmpty else { return "Do que é o lembrete?" }
            return await addReminder(title)
        default:
            guard let url = JarvisPhonePlanner.link(for: request) else {
                return "Não consegui abrir isso no iPhone."
            }
            openLink(url)
            return "Aberto no iPhone."
        }
    }
}

@MainActor
final class JarvisPhoneCoordinator {
    static let shared = JarvisPhoneCoordinator()

    func handle(_ request: JarvisPhoneRequest) async {
        switch JarvisPhoneSafety.decide(request.action) {
        case .refuse(let message):
            await OpenAIRealtimeService.shared.sendPhoneResult(id: request.id, result: message)
        case .confirm:
            JarvisSessionStore.shared.pendingPhone = request
        case .run:
            let result = await JarvisPhoneRunner.perform(request)
            await OpenAIRealtimeService.shared.sendPhoneResult(id: request.id, result: result)
        }
    }

    func confirmPending() async {
        guard let request = JarvisSessionStore.shared.pendingPhone else { return }
        JarvisSessionStore.shared.pendingPhone = nil
        let result = await JarvisPhoneRunner.perform(request)
        await OpenAIRealtimeService.shared.sendPhoneResult(id: request.id, result: result)
    }

    func cancelPending() async {
        guard let request = JarvisSessionStore.shared.pendingPhone else { return }
        JarvisSessionStore.shared.pendingPhone = nil
        await OpenAIRealtimeService.shared.sendPhoneResult(id: request.id, result: "O Igor cancelou no iPhone.")
    }
}
