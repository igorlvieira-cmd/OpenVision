// OpenVision - Constants.swift
// App-wide constants

import Foundation

enum Constants {
    // MARK: - OpenClaw

    enum OpenClaw {
        /// Maximum reconnection attempts before giving up
        static let maxReconnectAttempts = 12

        /// Initial reconnection delay in seconds
        static let initialReconnectDelay: TimeInterval = 1.0

        /// Maximum reconnection delay in seconds
        static let maxReconnectDelay: TimeInterval = 30.0

        /// Heartbeat ping interval in seconds
        static let heartbeatInterval: TimeInterval = 20.0

        /// Pong timeout in seconds
        static let pongTimeout: TimeInterval = 10.0
    }

    // MARK: - Gemini Live

    enum GeminiLive {
        /// WebSocket endpoint for Gemini Live API
        static let websocketEndpoint = "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"

        /// Model name (native audio model for real-time voice + video)
        static let modelName = "models/gemini-2.5-flash-native-audio-preview-12-2025"

        /// Text model for one-off requests over REST (meeting summaries), with the same API key.
        static let textModelName = "gemini-2.5-flash"

        /// Input audio sample rate (Hz)
        static let inputSampleRate = 16000

        /// Output audio sample rate (Hz)
        static let outputSampleRate = 24000

        /// Audio chunk size in milliseconds
        static let audioChunkMs = 100

        /// JPEG quality for video frames (0.0 - 1.0)
        static let videoJPEGQuality: CGFloat = 0.5

        /// Default video frame rate (fps)
        static let defaultVideoFPS = 1
    }

    // MARK: - OpenAI Realtime

    enum OpenAIRealtime {
        /// Path appended to the OpenAI base URL to reach the Realtime WebSocket.
        /// The base URL's https:// scheme is rewritten to wss:// at connect time.
        static let websocketPath = "/realtime"

        /// Realtime model id (GA). Override in settings for a pinned snapshot.
        static let modelName = "gpt-realtime"

        /// Default realtime voice.
        static let voice = "marin"

        /// Input audio sample rate (Hz). OpenAI Realtime uses 24 kHz PCM16 mono.
        static let inputSampleRate = 24000

        /// Output audio sample rate (Hz). OpenAI Realtime emits 24 kHz PCM16 mono.
        static let outputSampleRate = 24000

        /// JPEG quality for video frames sent as image messages (0.0 - 1.0)
        static let videoJPEGQuality: CGFloat = 0.5

        /// Default video frame rate (fps)
        static let defaultVideoFPS = 1
    }

    // MARK: - Voice

    enum Voice {
        /// Default wake word. A lone "Jarvis", also "ei jarvis", "hey jarvis" and "ok jarvis".
        /// "Ok Vision" and "Hey Vision" stay as fallbacks.
        static let defaultWakeWord = WakePhrases.primary

        /// Wake word cooldown to prevent double-detection (seconds)
        static let wakeWordCooldown: TimeInterval = 0.8

        /// Command capture timeout (seconds)
        static let commandTimeout: TimeInterval = 10.0

        /// Silence timeout to end command capture (seconds).
        ///
        /// FALLBACK ONLY — used when acoustic VAD is unavailable. It measures "no new transcript
        /// for N seconds", not silence. Partials can gap about 1s mid-sentence, so this stays
        /// above that and no longer adds a flat 4s to every turn. With VAD the turn is
        /// committed from real end-of-speech plus `vadCommitGrace` instead.
        static let silenceTimeout: TimeInterval = 2.0

        /// Extra wait after VAD reports end-of-speech before committing the turn (seconds).
        ///
        /// Short on purpose: Silero has already absorbed ~0.75s of silence hysteresis before it
        /// fires, and speech resuming inside this window cancels the commit. This buys a little
        /// room for the recognizer's final partial to land, which trails the audio slightly.
        static let vadCommitGrace: TimeInterval = 0.20

        /// Default conversation timeout (seconds)
        static let conversationTimeout: TimeInterval = 30.0
    }

    // MARK: - Audio

    enum Audio {
        /// PCM format: 16-bit signed integer
        static let pcmBitDepth = 16

        /// Mono channel count
        static let monoChannels = 1

        /// Audio buffer size in samples
        static let bufferSize = 1024
    }

    // MARK: - Camera

    enum Camera {
        /// Maximum photo dimension for compression
        static let maxPhotoDimension: CGFloat = 512

        /// JPEG compression quality for photos
        static let photoJPEGQuality: CGFloat = 0.5

        /// Photo capture timeout (seconds)
        static let captureTimeout: TimeInterval = 10.0
    }

    // MARK: - UI

    enum UI {
        /// Animation duration for state transitions
        static let animationDuration: TimeInterval = 0.3

        /// Debounce interval for search/filter
        static let debounceInterval: TimeInterval = 0.3
    }

    // MARK: - Storage

    enum Storage {
        /// Settings file name
        static let settingsFileName = "settings.json"

        /// Conversations file name
        static let conversationsFileName = "conversations.json"

        /// Maximum conversations to keep
        static let maxConversations = 100

        /// Conversation inactivity timeout before starting new (seconds)
        static let conversationInactivityTimeout: TimeInterval = 300 // 5 minutes
    }
}

/// One word of the recognizer, with timing when Apple Speech provides it.
struct WakeSegment: Equatable {
    var text: String
    var timestamp: TimeInterval
    var duration: TimeInterval
}

/// Wake phrases. The name is the single word "Jarvis".
/// "ei jarvis", "hey jarvis" and "ok jarvis" also count, and so do the old Vision phrases.
enum WakePhrases {
    static let primary = "Jarvis"
    /// Gap before a lone "jarvis" that counts as a new utterance. Apple Speech reports this
    /// as the time between the previous segment and the word itself.
    static let bareWordPause: TimeInterval = 0.4
    /// Filler allowed in front of a wake phrase ("uh, jarvis").
    static let startLeeway = 12
    /// Words that may sit alone in front of "jarvis" without making it mid-sentence.
    static let bareFillers: Set<String> = ["uh", "um", "hum", "hmm", "ah", "oh", "eh", "oi", "ei"]
    static let prefixed = ["ei jarvis", "hey jarvis", "ok jarvis", "okay jarvis", "o.k. jarvis", "o k jarvis"]
    static let visionFallbacks = [
        "ok vision", "okay vision", "o.k. vision", "o k vision",
        "hey vision", "hi vision",
        "a vision", "heavy vision", "have vision", "obey vision", "oak vision",
    ]
    static let contextualHints = ["Jarvis", "Ei Jarvis", "Hey Jarvis", "Ok Jarvis", "Ok Vision", "Okay Vision", "Hey Vision"]

    /// Multi-word phrases, longest first. The bare name is not in this list.
    static func phraseList(custom: String) -> [String] {
        var seen = Set<String>()
        var phrases: [String] = []
        let customLower = custom.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let customPhrase = (customLower.isEmpty || customLower == "jarvis") ? [] : [customLower]
        for phrase in prefixed + visionFallbacks + customPhrase where !phrase.isEmpty {
            if seen.insert(phrase).inserted { phrases.append(phrase) }
        }
        return phrases.sorted { $0.count > $1.count }
    }

    /// True when the text should wake the app.
    /// A lone "jarvis" counts only at the start of the utterance, or after `bareWordPause`
    /// when segment timestamps are present. Without timestamps the lone word counts only at the start.
    static func matches(_ text: String, custom: String, segments: [WakeSegment] = []) -> Bool {
        let lower = text.lowercased()
        if phraseList(custom: custom).contains(where: { wholeWordRange(of: $0, in: lower) != nil }) {
            return true
        }
        return bareJarvisAccepted(text, segments: segments)
    }

    /// True when a wake phrase, including a lone "jarvis", sits at the start. Used to reject echo.
    static func isAtStart(_ text: String, custom: String, leeway: Int = startLeeway) -> Bool {
        let lower = text.lowercased()
        for phrase in phraseList(custom: custom) + ["jarvis"] {
            if let range = wholeWordRange(of: phrase, in: lower),
               lower.distance(from: lower.startIndex, to: range.lowerBound) <= leeway {
                return true
            }
        }
        return false
    }

    /// Drops a wake phrase from the front of a command. A lone "jarvis" later in the sentence stays.
    static func stripLeading(_ text: String, custom: String) -> String {
        let lower = text.lowercased()
        var best: Range<String.Index>?
        for phrase in phraseList(custom: custom) {
            guard let range = wholeWordRange(of: phrase, in: lower) else { continue }
            guard lower.distance(from: lower.startIndex, to: range.lowerBound) <= startLeeway else { continue }
            best = preferred(best, range)
        }
        if bareJarvisAtUtteranceStart(text), let range = wholeWordRange(of: "jarvis", in: lower) {
            best = preferred(best, range)
        }
        guard let best else { return text }
        return trimCommand(String(text[best.upperBound...]))
    }

    /// Text after the wake phrase that fired. Empty when nothing fired.
    static func commandAfterWake(_ text: String, custom: String, segments: [WakeSegment] = []) -> String {
        let lower = text.lowercased()
        var best: Range<String.Index>?
        for phrase in phraseList(custom: custom) {
            if let range = wholeWordRange(of: phrase, in: lower),
               best == nil || range.lowerBound < best!.lowerBound {
                best = range
            }
        }
        if bareJarvisAccepted(text, segments: segments),
           let range = wholeWordRange(of: "jarvis", in: lower),
           best == nil || range.lowerBound < best!.lowerBound {
            best = range
        }
        guard let best else { return "" }
        return trimCommand(String(text[best.upperBound...]))
    }

    /// The lone name is the first word, or it has a single filler ("uh", "oi") in front.
    static func bareJarvisAtUtteranceStart(_ text: String) -> Bool {
        let lower = text.lowercased()
        guard let range = wholeWordRange(of: "jarvis", in: lower) else { return false }
        let prefix = String(lower[..<range.lowerBound])
        let words = prefix.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if words.isEmpty { return true }
        return words.count == 1 && bareFillers.contains(words[0])
    }

    static func bareJarvisAccepted(_ text: String, segments: [WakeSegment]) -> Bool {
        guard wholeWordRange(of: "jarvis", in: text.lowercased()) != nil else { return false }
        if bareJarvisAtUtteranceStart(text) { return true }
        guard !segments.isEmpty,
              let index = segments.firstIndex(where: { wholeWordRange(of: "jarvis", in: $0.text.lowercased()) != nil })
        else { return false }
        if index == 0 { return true }
        let previous = segments[index - 1]
        let gap = segments[index].timestamp - (previous.timestamp + previous.duration)
        return gap >= bareWordPause
    }

    private static func preferred(_ best: Range<String.Index>?, _ range: Range<String.Index>) -> Range<String.Index> {
        guard let best else { return range }
        if range.lowerBound < best.lowerBound { return range }
        if range.lowerBound == best.lowerBound && range.upperBound > best.upperBound { return range }
        return best
    }

    private static func trimCommand(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
    }

    private static func wholeWordRange(of phrase: String, in lower: String) -> Range<String.Index>? {
        guard !phrase.isEmpty else { return nil }
        var search = lower.startIndex
        while let found = lower.range(of: phrase, range: search..<lower.endIndex) {
            let beforeOK = found.lowerBound == lower.startIndex || !isWord(lower[lower.index(before: found.lowerBound)])
            let afterOK = found.upperBound == lower.endIndex || !isWord(lower[found.upperBound])
            if beforeOK && afterOK { return found }
            search = lower.index(after: found.lowerBound)
        }
        return nil
    }

    private static func isWord(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }
}
