// OpenVision - GlassesManager.swift
// Singleton manager for Meta Ray-Ban glasses via DAT SDK 1.1.1
//
// A started DeviceSession stays up whenever glasses are registered and connected, with
// MWDATInputs attached and no camera stream. The app cannot cancel system music on the
// touchpad or the system capture photo. With Jarvis on, a short capture press and a
// touchpad select open or close that conversation. Hold still takes a photo.

import Foundation
import SwiftUI
import CoreMedia
import OSLog
import MWDATCore
import MWDATCamera
import MWDATInputs

/// Manages Meta Ray-Ban glasses registration, the button session, and camera capture.
@MainActor
final class GlassesManager: ObservableObject {
    // MARK: - Singleton

    static let shared = GlassesManager()

    // MARK: - Published Properties

    /// Whether the app is registered with Meta AI
    @Published var isRegistered: Bool = false

    /// Currently connected device identifier
    @Published var connectedDevice: DeviceIdentifier?

    /// Number of connected devices
    @Published var connectedDeviceCount: Int = 0

    /// Whether camera streaming is active
    @Published var isStreaming: Bool = false

    /// True once MWDATInputs reports `.active`. Button gestures are delivered only then,
    /// and they do not require `isStreaming`.
    @Published var areButtonsActive: Bool = false

    /// On-screen DAT diagnosis. Not a Bluetooth link and not registration.
    @Published private(set) var sessionStateText = "ausente"
    @Published private(set) var inputsStateText = "ausente"
    @Published private(set) var lastInputText = "nenhum"
    @Published private(set) var inputRecords: [GlassesInputRecord] = []
    private var inputRing = GlassesInputRing()

    var inputDiagnostics: String {
        "sessão: \(sessionStateText) · inputs: \(inputsStateText) · último: \(lastInputText)"
    }

    /// Last captured video frame
    @Published var lastFrame: UIImage?

    /// When `lastFrame` was received. Lets the live loop tell a fresh frame from a stale one when
    /// the Bluetooth stream throttles under head motion (so it doesn't describe an old view).
    private(set) var lastFrameTime: Date = .distantPast

    /// Last captured photo data
    @Published var lastPhotoData: Data?

    /// Error message for UI display
    @Published var errorMessage: String?

    // MARK: - Private Properties

    private let wearables = Wearables.shared
    // 1.1.1: DeviceSession is the device link (buttons live here). Camera owns the hardware.
    // camera.stream is the continuous video child. camera.photo is the standalone still.
    // Stopping the camera releases the hardware and leaves the session and inputs up.
    private var deviceSession: DeviceSession?
    private var sessionDeviceID: DeviceIdentifier?
    private var camera: Camera?
    private var inputs: Inputs?
    private var sessionOpenTask: Task<Bool, Never>?

    // Listener tokens (retained to keep subscriptions active)
    private var registrationTask: Task<Void, Never>?
    private var devicesTask: Task<Void, Never>?
    private var sessionErrorTask: Task<Void, Never>?
    private var sessionStateTask: Task<Void, Never>?
    private var inputsTask: Task<Void, Never>?
    private var inputsStateToken: (any AnyListenerToken)?
    private var inputsErrorToken: (any AnyListenerToken)?
    private var stateListenerToken: (any AnyListenerToken)?
    private var videoFrameListenerToken: (any AnyListenerToken)?
    private var photoDataListenerToken: (any AnyListenerToken)?
    private var errorListenerToken: (any AnyListenerToken)?

    /// In-flight standalone photo. A newer capture finishes the previous one with nil.
    private var photoWait: PhotoWait?

    // MARK: - Callbacks

    /// Called when a video frame is received
    var onVideoFrame: ((UIImage) -> Void)?

    /// Called with the raw sample buffer for every video frame — used by SessionRecorder to mux
    /// the glasses POV into a movie file without going through UIImage. Independent of `onVideoFrame`.
    var onVideoSampleBuffer: ((CMSampleBuffer) -> Void)?

    /// Called when a photo is captured
    var onPhotoCaptured: ((Data) -> Void)?

    /// Capture-button gesture from MWDATInputs. Delivered with or without a camera stream.
    var onCaptureGesture: ((GlassesButtonGesture) -> Void)?

    // MARK: - Initialization

    private init() {
        print("[GlassesManager] Initializing")
        setupRegistrationListener()
        setupDevicesListener()
    }

    // MARK: - Registration

    /// Register app with Meta AI
    func register() async throws {
        print("[GlassesManager] Starting registration")

        // Check if already registered
        for await state in wearables.registrationStateStream() {
            if case .registered = state {
                print("[GlassesManager] Already registered")
                isRegistered = true
                _ = await ensureControlSession()
                return
            }
            break
        }

        // Start registration flow. 1.1.0+ throws RegistrationError.unauthorized
        // (no Meta AI hand-off) when the Wearables project has not authorized this app.
        try await wearables.startRegistration()
        print("[GlassesManager] Registration initiated, waiting for Meta AI callback")
    }

    /// Unregister app from Meta AI
    func unregister() async {
        print("[GlassesManager] Starting unregistration")

        endControlSession()

        do {
            try await wearables.startUnregistration()
            isRegistered = false
            connectedDevice = nil
            connectedDeviceCount = 0
            errorMessage = nil
            print("[GlassesManager] Unregistration successful")
        } catch {
            errorMessage = "Unregister failed: \(error.localizedDescription)"
            print("[GlassesManager] Unregistration error: \(error)")
        }
    }

    // MARK: - Control session (buttons, no camera)

    /// Start the device session and attach button input if glasses are registered and connected.
    /// Safe to call repeatedly. Does not start the camera.
    @discardableResult
    func ensureControlSession() async -> Bool {
        guard isRegistered else {
            print("[GlassesManager] Control session skipped — not registered")
            return false
        }
        guard let deviceId = connectedDevice else {
            print("[GlassesManager] Control session skipped — no device")
            return false
        }
        if let session = deviceSession, session.state == .started, sessionDeviceID == deviceId {
            attachInputs(on: session)
            return true
        }
        if let sessionOpenTask {
            return await sessionOpenTask.value
        }
        let task = Task { @MainActor in
            await self.openControlSession(deviceId: deviceId)
        }
        sessionOpenTask = task
        let opened = await task.value
        sessionOpenTask = nil
        return opened
    }

    // MARK: - Streaming

    /// Start camera streaming from glasses. Reuses the button session; does not replace it.
    func startStreaming() async {
        guard !isStreaming else {
            print("[GlassesManager] Already streaming")
            return
        }
        guard await ensureControlSession(), let session = deviceSession, session.state == .started else {
            if errorMessage == nil {
                errorMessage = isRegistered ? "No glasses connected" : "Not registered with Meta AI"
            }
            return
        }

        // Request camera permission first (like xmeta does)
        do {
            var status = try await wearables.checkPermissionStatus(.camera)
            print("[GlassesManager] Camera permission status: \(status)")

            if status != .granted {
                print("[GlassesManager] Requesting camera permission...")
                status = try await wearables.requestPermission(.camera)
                print("[GlassesManager] After request, status: \(status)")
            }

            guard status == .granted else {
                errorMessage = "Camera permission denied"
                print("[GlassesManager] Camera permission not granted")
                return
            }
        } catch {
            errorMessage = "Permission error: \(error.localizedDescription)"
            print("[GlassesManager] Permission error: \(error)")
            return
        }

        // A still-photo camera, if one is attached, must be released before the stream.
        stopCameraHardware()

        let config = StreamConfiguration(
            videoCodec: .raw,
            resolution: .medium,
            frameRate: 30
        )

        do {
            guard let cam = try session.addCamera(config: config) else {
                errorMessage = "Failed to attach camera to device session"
                print("[GlassesManager] addCamera returned nil")
                return
            }
            camera = cam
            setupStreamListeners(stream: cam.stream)
            cam.stream.start()
            isStreaming = true
            print("[GlassesManager] Streaming started successfully")
        } catch {
            errorMessage = "Stream start failed: \(error.localizedDescription)"
            print("[GlassesManager] Stream start error: \(error)")
            stopCameraHardware()
        }
    }

    /// Stop camera streaming. The device session and button input stay up.
    func stopStreaming() async {
        guard isStreaming || camera != nil else { return }

        print("[GlassesManager] Stopping camera stream")
        stopCameraHardware()
        print("[GlassesManager] Streaming stopped")
    }

    /// Capture one still with `camera.photo` (experimental). Does not leave a video stream running.
    /// An active stream is stopped first — Photo and Stream share the camera hardware.
    @discardableResult
    func captureStandalonePhoto() async -> Data? {
        photoWait?.resume(nil)

        guard await ensureControlSession(), let session = deviceSession, session.state == .started else {
            errorMessage = "Glasses are not ready for a photo"
            return nil
        }

        do {
            var status = try await wearables.checkPermissionStatus(.camera)
            if status != .granted {
                status = try await wearables.requestPermission(.camera)
            }
            guard status == .granted else {
                errorMessage = "Camera permission denied"
                return nil
            }
        } catch {
            errorMessage = "Permission error: \(error.localizedDescription)"
            print("[GlassesManager] Permission error: \(error)")
            return nil
        }

        // Stream and Photo compete. Release the stream, then attach a camera we do not stream.
        stopCameraHardware()

        let cam: Camera
        do {
            guard let added = try session.addCamera(config: StreamConfiguration(
                videoCodec: .raw,
                resolution: .medium,
                frameRate: 24
            )) else {
                errorMessage = "Couldn't attach the glasses camera"
                return nil
            }
            cam = added
            camera = added
        } catch {
            errorMessage = "Camera error: \(error.localizedDescription)"
            print("[GlassesManager] addCamera for photo failed: \(error)")
            return nil
        }

        print("[GlassesManager] Starting standalone photo")
        return await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            let wait = PhotoWait()
            wait.continuation = continuation
            photoWait = wait

            // Subscribe before start() so the .started transition is not missed.
            wait.dataToken = cam.photo.photoDataPublisher.listen { [weak self] capture in
                // The publisher callback is not on the main actor. UIImage is, so the
                // conversion happens inside the hop, not in this closure.
                let raw = capture.imageData
                Task { @MainActor in
                    let jpeg = Self.jpegData(from: raw)
                    self?.finishPhoto(wait, data: jpeg, camera: cam)
                }
            }
            wait.errorToken = cam.photo.errorPublisher.listen { [weak self] error in
                Task { @MainActor in
                    print("[GlassesManager] Photo error: \(error)")
                    self?.errorMessage = error.localizedDescription
                    self?.finishPhoto(wait, data: nil, camera: cam)
                }
            }
            wait.stateToken = cam.photo.statePublisher.listen { state in
                Task { @MainActor in
                    print("[GlassesManager] Photo state: \(state)")
                    guard state == .started, !wait.didRequestCapture else { return }
                    wait.didRequestCapture = true
                    // medium/high: a conversation still, not a full-resolution transfer.
                    cam.photo.capturePhoto(resolution: .medium, quality: .high)
                }
            }
            cam.photo.start()
            wait.timeout = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                guard !Task.isCancelled else { return }
                self.errorMessage = "Photo capture timed out"
                self.finishPhoto(wait, data: nil, camera: cam)
            }
        }
    }

    /// Capture a photo from the glasses camera. Works without a video stream.
    func capturePhoto() async {
        if await captureStandalonePhoto() == nil {
            print("[GlassesManager] Standalone photo returned no image")
        }
    }

    // MARK: - Private Methods

    private func setupRegistrationListener() {
        registrationTask = Task {
            for await state in wearables.registrationStateStream() {
                let registered: Bool
                switch state {
                case .registered:
                    registered = true
                case .unavailable, .available, .registering:
                    registered = false
                }
                let wasRegistered = self.isRegistered
                self.isRegistered = registered
                print("[GlassesManager] Registration state: \(state)")
                if registered && !wasRegistered && self.connectedDevice != nil {
                    _ = await self.ensureControlSession()
                } else if !registered && wasRegistered {
                    self.endControlSession()
                }
            }
        }
    }

    private func setupDevicesListener() {
        devicesTask = Task {
            for await devices in wearables.devicesStream() {
                let next = devices.first
                let changed = next != self.connectedDevice
                self.connectedDeviceCount = devices.count
                self.connectedDevice = next
                print("[GlassesManager] Devices updated: \(devices.count) connected")
                guard changed else { continue }
                if next == nil {
                    self.endControlSession()
                } else if self.isRegistered {
                    _ = await self.ensureControlSession()
                }
            }
        }
    }

    private func openControlSession(deviceId: DeviceIdentifier) async -> Bool {
        endControlSession()

        if let device = wearables.deviceForIdentifier(deviceId) {
            print("[GlassesManager] Device \(device.nameOrId()): type=\(device.deviceType()) link=\(device.linkState) compatibility=\(device.compatibility())")
            if device.compatibility() == .deviceUpdateRequired {
                errorMessage = "Glasses firmware update required — update in the Meta AI app"
            } else if device.compatibility() == .sdkUpdateRequired {
                errorMessage = "Glasses too new for this SDK version"
            }
        } else {
            print("[GlassesManager] deviceForIdentifier returned nil")
        }

        let selector = SpecificDeviceSelector(device: deviceId)
        let session: DeviceSession
        do {
            // 1.1.0+ throws DeviceSessionError.notRegistered when the app is not registered.
            session = try wearables.createSession(deviceSelector: selector)
        } catch {
            sessionStateText = "erro"
            errorMessage = "Couldn't open the glasses session: \(error.localizedDescription)"
            print("[GlassesManager] createSession failed: \(error)")
            return false
        }
        deviceSession = session
        sessionDeviceID = deviceId

        let stateStream = session.stateStream()
        sessionErrorTask = Task { [weak self] in
            for await error in session.errorStream() {
                await MainActor.run {
                    print("[GlassesManager] Device session error: \(error) — \(error.description)")
                    self?.errorMessage = "Session error: \(error.description)"
                }
            }
        }

        do {
            print("[GlassesManager] Starting device session...")
            try session.start()
        } catch {
            errorMessage = "Session start failed: \(error.localizedDescription)"
            print("[GlassesManager] session.start failed: \(error)")
            endControlSession()
            return false
        }

        let started = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let gate = ResumeOnce()
            sessionStateTask = Task { @MainActor [weak self] in
                for await state in stateStream {
                    let label = String(describing: state)
                    print("[GlassesManager] Device session state: \(label)")
                    self?.sessionStateText = label
                    if state == .started || state == .stopped, gate.claim() {
                        continuation.resume(returning: state == .started)
                    }
                }
                if gate.claim() {
                    continuation.resume(returning: false)
                }
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard gate.claim() else { return }
                self?.sessionStateText = "timeout"
                continuation.resume(returning: false)
            }
        }
        guard started, deviceSession === session else {
            errorMessage = "Device session did not start (\(sessionStateText))"
            print("[GlassesManager] Device session failed to reach .started")
            dumpSDKLogs(since: 30)
            endControlSession()
            return false
        }

        attachInputs(on: session)
        print("[GlassesManager] Control session started")
        return true
    }

    /// Button input only. `consumeBack` stays false so we don't swallow the glasses' back gesture.
    /// Adding the capability starts it; there is no separate Inputs permission to request.
    private func attachInputs(on session: DeviceSession) {
        guard inputs == nil else { return }
        let configuration = InputsConfiguration(
            sources: [.captouch, .captureButton, .actionButton],
            consumeBack: false
        )
        do {
            guard let attached = try session.addInputs(configuration: configuration) else {
                inputsStateText = "nil"
                print("[GlassesManager] addInputs returned nil")
                errorMessage = "Glasses buttons are unavailable"
                return
            }
            inputs = attached
            inputsStateToken = attached.statePublisher.listen { [weak self] state in
                Task { @MainActor in
                    let label = String(describing: state)
                    print("[GlassesManager] Inputs state: \(label)")
                    self?.inputsStateText = label
                    self?.areButtonsActive = (state == .active)
                }
            }
            inputsErrorToken = attached.errorPublisher.listen { [weak self] error in
                Task { @MainActor in
                    print("[GlassesManager] Inputs error: \(error)")
                    self?.inputsStateText = "erro"
                    self?.areButtonsActive = false
                    self?.errorMessage = "Glasses buttons: \(error.localizedDescription)"
                }
            }
            inputsTask = Task { [weak self] in
                for await event in attached.events {
                    await MainActor.run { self?.handleInput(event) }
                }
            }
            inputsStateText = "anexado"
            print("[GlassesManager] Inputs attached")
        } catch {
            inputsStateText = "erro"
            print("[GlassesManager] addInputs failed: \(error)")
            errorMessage = "Glasses buttons: \(error.localizedDescription)"
        }
    }

    private func handleInput(_ event: InputEvent) {
        let noted = Self.describe(event)
        recordInput(source: noted.source, type: noted.type)
        lastInputText = "\(noted.source) · \(noted.type)"
        guard let gesture = GlassesButtonRouter.gesture(for: noted.raw) else { return }
        print("[GlassesManager] Glasses gesture: \(gesture)")
        onCaptureGesture?(gesture)
    }

    private func recordInput(source: String, type: String) {
        inputRing.append(source: source, type: type, at: Date())
        inputRecords = inputRing.records
    }

    private struct InputNote {
        var source: String
        var type: String
        var raw: GlassesRawInput
    }

    private static func describe(_ event: InputEvent) -> InputNote {
        switch event {
        case .capture(let press, source: let source, timestampMs: _):
            let raw: GlassesRawInput
            let type: String
            switch press {
            case .shortPress:
                raw = .captureShort
                type = "capture.shortPress"
            case .doublePress:
                raw = .captureDouble
                type = "capture.doublePress"
            case .hold:
                raw = .captureHold
                type = "capture.hold"
            }
            return InputNote(source: String(describing: source), type: type, raw: raw)
        case .button(let kind, source: let source, timestampMs: _):
            switch kind {
            case .action:
                return InputNote(
                    source: String(describing: source),
                    type: "button.action",
                    raw: .actionButton
                )
            }
        case .nav(let direction, source: let source, timestampMs: _):
            return InputNote(
                source: String(describing: source),
                type: "nav.\(direction)",
                raw: .touchpadNav
            )
        case .select(source: let source, timestampMs: _):
            return InputNote(
                source: String(describing: source),
                type: "select",
                raw: .touchpadSelect
            )
        case .back(source: let source, timestampMs: _):
            return InputNote(source: String(describing: source), type: "back", raw: .touchpadBack)
        case .drag(let action, x: _, y: _, dx: _, dy: _, source: let source, timestampMs: _):
            return InputNote(
                source: String(describing: source),
                type: "drag.\(action)",
                raw: .touchpadDrag
            )
        }
    }

    private func finishPhoto(_ wait: PhotoWait, data: Data?, camera cam: Camera) {
        guard !wait.resumed else { return }
        wait.resumed = true
        wait.timeout?.cancel()
        wait.dataToken = nil
        wait.errorToken = nil
        wait.stateToken = nil
        if photoWait === wait { photoWait = nil }
        cam.photo.stop()
        cam.stop()
        if camera === cam {
            camera = nil
            cleanupStreamListeners()
            isStreaming = false
        }
        if let data {
            lastPhotoData = data
            onPhotoCaptured?(data)
            print("[GlassesManager] Standalone photo: \(data.count) bytes")
        }
        wait.continuation?.resume(returning: data)
        wait.continuation = nil
    }

    /// JPEG for the conversation. `camera.photo` may hand back HEIC; UIImage decodes both on iOS.
    /// UIImage is main-actor isolated, so this must be called from the main actor.
    @MainActor
    private static func jpegData(from data: Data) -> Data {
        guard let image = UIImage(data: data),
              let jpeg = image.jpegData(compressionQuality: 0.8) else {
            return data
        }
        return jpeg
    }

    private func stopCameraHardware() {
        camera?.stop()
        cleanupStreamListeners()
        camera = nil
        isStreaming = false
        lastFrame = nil
        lastFrameTime = .distantPast
    }

    /// Drop the device link, buttons, and camera. Idempotent.
    private func endControlSession() {
        photoWait?.resume(nil)
        photoWait = nil
        inputsTask?.cancel()
        inputsTask = nil
        inputsStateToken = nil
        inputsErrorToken = nil
        areButtonsActive = false
        inputsStateText = "ausente"
        sessionStateTask?.cancel()
        sessionStateTask = nil
        sessionStateText = "ausente"
        if inputs != nil {
            try? deviceSession?.removeInputs()
            inputs = nil
        }
        stopCameraHardware()
        sessionErrorTask?.cancel()
        sessionErrorTask = nil
        deviceSession?.stop()
        deviceSession = nil
        sessionDeviceID = nil
    }

    private func setupStreamListeners(stream: MWDATCamera.Stream) {
        // State listener
        stateListenerToken = stream.statePublisher.listen { [weak self] state in
            Task { @MainActor in
                switch state {
                case .streaming:
                    self?.isStreaming = true
                case .stopped:
                    self?.isStreaming = false
                case .starting, .waitingForDevice, .stopping, .paused:
                    break
                }
            }
        }

        // Video frame listener
        videoFrameListenerToken = stream.videoFramePublisher.listen { [weak self] frame in
            Task { @MainActor in
                // Hand the raw sample buffer to the recorder (if any). SessionRecorder immediately
                // hops it onto its own writer queue, so this stays cheap even at 30fps.
                self?.onVideoSampleBuffer?(frame.sampleBuffer)
                if let image = frame.makeUIImage() {
                    self?.lastFrame = image
                    self?.lastFrameTime = Date()
                    self?.onVideoFrame?(image)
                }
            }
        }

        // Photo data listener — only the in-stream capture API (`stream.capturePhoto`).
        // Button presses are MWDATInputs events and do not depend on this publisher.
        photoDataListenerToken = stream.photoDataPublisher.listen { [weak self] photoData in
            Task { @MainActor in
                let data = photoData.data
                self?.lastPhotoData = data
                self?.onPhotoCaptured?(data)
                print("[GlassesManager] Stream photo: \(data.count) bytes")
            }
        }

        // Error listener
        errorListenerToken = stream.errorPublisher.listen { [weak self] error in
            Task { @MainActor in
                // The raw video codec pauses by design when the app leaves the foreground
                // (screen lock, app switch) and the SDK reports that as a scary-sounding
                // error ("Critical error, the stream should end" — issue #55). Only alert
                // for errors that happen while the user is actually looking at the app.
                if UIApplication.shared.applicationState == .active {
                    self?.errorMessage = error.localizedDescription
                }
                print("[GlassesManager] Stream error: \(error)")
            }
        }
    }

    /// TEMP DIAGNOSTIC (issue #55 follow-up): the DAT SDK logs its teardown reasons via OSLog,
    /// which `devicectl --console` can't see. The app CAN read its own process's entries, so on
    /// session failure dump every non-Apple subsystem line from the last `seconds` to stdout.
    private func dumpSDKLogs(since seconds: TimeInterval) {
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let position = store.position(date: Date().addingTimeInterval(-seconds))
            let entries = try store.getEntries(at: position)
            print("[GlassesManager] ===== SDK log dump (last \(Int(seconds))s) =====")
            for entry in entries {
                guard let log = entry as? OSLogEntryLog else { continue }
                let sub = log.subsystem
                guard !sub.isEmpty, !sub.hasPrefix("com.apple") else { continue }
                print("[SDKLOG] \(sub)/\(log.category) [\(log.level.rawValue)] \(log.composedMessage)")
            }
            print("[GlassesManager] ===== end SDK log dump =====")
        } catch {
            print("[GlassesManager] OSLogStore dump failed: \(error)")
        }
    }

    private func cleanupStreamListeners() {
        stateListenerToken = nil
        videoFrameListenerToken = nil
        photoDataListenerToken = nil
        errorListenerToken = nil
    }
}

/// One standalone photo attempt. Class so the timeout and the publishers share a resume flag.
private final class PhotoWait {
    var resumed = false
    var didRequestCapture = false
    var continuation: CheckedContinuation<Data?, Never>?
    var dataToken: (any AnyListenerToken)?
    var errorToken: (any AnyListenerToken)?
    var stateToken: (any AnyListenerToken)?
    var timeout: Task<Void, Never>?

    func resume(_ data: Data?) {
        guard !resumed else { return }
        resumed = true
        timeout?.cancel()
        dataToken = nil
        errorToken = nil
        stateToken = nil
        continuation?.resume(returning: data)
        continuation = nil
    }
}

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
