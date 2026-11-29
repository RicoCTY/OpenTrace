import AVFoundation
import Observation
import Speech
import SwiftUI
import UIKit
import WTCore

@MainActor
@Observable
final class SpeechCapture {
    private(set) var transcript = ""
    private(set) var didListen = false
    private(set) var levels: [CGFloat] = Array(repeating: 0.08, count: 32)

    private let engine = AVAudioEngine()
    private var fan = BufferFan()
    private var lanes: [Lane] = []
    private var tasks: [SFSpeechRecognitionTask] = []
    private var tapInstalled = false
    private var chain: Task<Void, Never>?
    private var chainID = 0

    func enqueue(_ body: @escaping @MainActor () async -> Void) {
        chainID += 1
        let id = chainID
        let previous = chain
        let next = Task { @MainActor in
            await previous?.value
            await body()
        }
        chain = next
        Task { @MainActor in
            await next.value
            if self.chainID == id { self.chain = nil }
        }
    }

    func authorize() async -> Bool {
        let speech = await Self.speechAllowed()
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    func start(chinese: Bool, locale: Locale, hints: [String]) async throws {
        shutdown()
        transcript = ""
        didListen = false
        levels = Array(repeating: 0.08, count: 32)
        let cleaned = hints
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let locales = Self.recognitionLocales(preferringChinese: chinese, locale: locale)
        let recognizers = locales.compactMap { SFSpeechRecognizer(locale: $0) }.filter(\.isAvailable)
        guard !recognizers.isEmpty else { throw SpeechCaptureError.unavailable }

        try await activateSession()

        let requests = recognizers.map { recognizer in
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            request.taskHint = .dictation
            if recognizer.supportsOnDeviceRecognition {
                request.requiresOnDeviceRecognition = true
            }
            if !cleaned.isEmpty {
                request.contextualStrings = Array(cleaned.prefix(40))
            }
            return request
        }
        fan = BufferFan()
        fan.requests = requests
        fan.onLevel = { [weak self] level in
            Task { @MainActor in
                self?.pushLevel(level)
            }
        }
        lanes = requests.map { _ in Lane() }
        let lanes = self.lanes
        tasks = zip(recognizers, requests).enumerated().map { index, pair in
            let lane = lanes[index]
            return pair.0.recognitionTask(with: pair.1) { result, _ in
                guard let result else { return }
                let spoken = result.bestTranscription.formattedString
                guard !spoken.isEmpty else { return }
                let segments = result.bestTranscription.segments
                let confidence = segments.isEmpty
                    ? 0.45
                    : Double(segments.map(\.confidence).reduce(0, +)) / Double(segments.count)
                lane.update(spoken, confidence: confidence)
            }
        }

        let input = engine.inputNode
        try installTap(on: input) { [fan] buffer, _ in
            fan.append(buffer)
        }
        tapInstalled = true
        engine.prepare()
        do {
            try engine.start()
        } catch {
            shutdown()
            deactivateSession()
            throw error
        }
        didListen = true
    }

    func stop() async -> String {
        endAudio()
        let wait: Duration = bestText().isEmpty ? .milliseconds(420) : .milliseconds(90)
        try? await Task.sleep(for: wait)
        let text = bestText()
        transcript = text
        shutdown()
        deactivateSession()
        return text
    }

    func cancel() {
        transcript = ""
        didListen = false
        levels = Array(repeating: 0.08, count: 32)
        shutdown()
        deactivateSession()
    }

    private func bestText() -> String {
        lanes
            .map { $0.snapshot() }
            .max { $0.score < $1.score }?
            .text ?? ""
    }

    private func endAudio() {
        fan.close()
        if engine.isRunning { engine.stop() }
        removeTap()
    }

    private func shutdown() {
        endAudio()
        tasks.forEach { $0.cancel() }
        tasks = []
        lanes = []
        fan = BufferFan()
    }

    private func removeTap() {
        guard tapInstalled else { return }
        engine.inputNode.removeTap(onBus: 0)
        tapInstalled = false
    }

    private func installTap(on input: AVAudioInputNode, block: @escaping AVAudioNodeTapBlock) throws {
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw SpeechCaptureError.unavailable
        }
        if #available(iOS 27, *) {
            try input.__installTap(onBus: 0, bufferSize: 1024, format: format, error: (), block: block)
        } else {
            input.installTap(onBus: 0, bufferSize: 1024, format: format, block: block)
        }
    }

    private func pushLevel(_ level: CGFloat) {
        guard didListen else { return }
        if levels.count != 32 { levels = Array(repeating: 0.08, count: 32) }
        levels.removeFirst()
        levels.append(level)
    }

    /// Activation is asynchronous so the main thread is not blocked while the session comes up.
    private func activateSession() async throws {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        } catch {
            try session.setCategory(.playAndRecord, mode: .default)
        }
        if #available(iOS 27, *) {
            let activated = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
                session.activate(options: []) { activated, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: activated)
                    }
                }
            }
            guard activated else { throw SpeechCaptureError.unavailable }
        } else {
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        }
    }

    private func deactivateSession() {
        let session = AVAudioSession.sharedInstance()
        if #available(iOS 27, *) {
            session.deactivate(options: .notifyOthersOnDeactivation) { _, _ in }
        } else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private static func recognitionLocales(preferringChinese: Bool, locale: Locale) -> [Locale] {
        let identifiers = preferringChinese
            ? ChineseScript.speechLocales
            : ["en-US", "zh-HK", "zh-CN"]
        let current = locale.identifier(.bcp47)
        var ordered = identifiers
        if !ordered.contains(current) { ordered.insert(current, at: 0) }
        var seen: Set<String> = []
        return ordered.compactMap { identifier in
            guard seen.insert(identifier).inserted else { return nil }
            return Locale(identifier: identifier)
        }
    }

    private static func speechAllowed() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .denied, .restricted:
            return false
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        @unknown default:
            return false
        }
    }
}

private enum SpeechCaptureError: Error {
    case unavailable
}

/// Fans one microphone buffer into every live Apple recognizer.
private final class BufferFan: @unchecked Sendable {
    var requests: [SFSpeechAudioBufferRecognitionRequest] = []
    var onLevel: (@Sendable (CGFloat) -> Void)?
    private let lock = NSLock()
    private var closed = false
    private var lastLevel = CFAbsoluteTimeGetCurrent()

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let current = closed ? [] : requests
        let report = !closed && CFAbsoluteTimeGetCurrent() - lastLevel > 0.05
        if report { lastLevel = CFAbsoluteTimeGetCurrent() }
        let handler = onLevel
        lock.unlock()
        for request in current {
            request.append(buffer)
        }
        if report, let handler {
            handler(Self.level(of: buffer))
        }
    }

    func close() {
        lock.lock()
        closed = true
        let current = requests
        requests = []
        lock.unlock()
        current.forEach { $0.endAudio() }
    }

    private static func level(of buffer: AVAudioPCMBuffer) -> CGFloat {
        guard let samples = buffer.floatChannelData?.pointee else { return 0.08 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0.08 }
        var sum: Float = 0
        for index in 0..<count {
            let sample = samples[index]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(count))
        return CGFloat(min(1, max(0, (rms - 0.004) / 0.11)))
    }
}

private final class Lane: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""
    private var score = 0.0

    func update(_ text: String, confidence: Double) {
        let score = confidence * Double(max(text.count, 1))
        lock.lock()
        if score >= self.score {
            self.text = text
            self.score = score
        }
        lock.unlock()
    }

    func snapshot() -> (text: String, score: Double) {
        lock.lock()
        defer { lock.unlock() }
        return (text, score)
    }
}

struct PressDrag: UIViewRepresentable {
    var onBegan: () -> Void
    var onMove: (CGFloat) -> Void
    var onEnded: (CGFloat, Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onBegan: onBegan, onMove: onMove, onEnded: onEnded)
    }

    func makeUIView(context: Context) -> PressDragView {
        let view = PressDragView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: PressDragView, context: Context) {
        context.coordinator.onBegan = onBegan
        context.coordinator.onMove = onMove
        context.coordinator.onEnded = onEnded
        uiView.coordinator = context.coordinator
    }

    final class Coordinator {
        var onBegan: () -> Void
        var onMove: (CGFloat) -> Void
        var onEnded: (CGFloat, Bool) -> Void

        init(onBegan: @escaping () -> Void, onMove: @escaping (CGFloat) -> Void, onEnded: @escaping (CGFloat, Bool) -> Void) {
            self.onBegan = onBegan
            self.onMove = onMove
            self.onEnded = onEnded
        }
    }
}

final class PressDragView: UIView {
    var coordinator: PressDrag.Coordinator?
    private var originY: CGFloat?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = false
        backgroundColor = .clear
        isAccessibilityElement = false
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard originY == nil, let touch = touches.first, let window else { return }
        originY = touch.location(in: window).y
        // Defer so the hold doesn't change SwiftUI layout inside the touch callback.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.originY != nil else { return }
            self.coordinator?.onBegan()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let originY, let touch = touches.first, let window else { return }
        coordinator?.onMove(touch.location(in: window).y - originY)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        end(touches, cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        end(touches, cancelled: true)
    }

    private func end(_ touches: Set<UITouch>, cancelled: Bool) {
        let translation: CGFloat
        if let originY, let touch = touches.first, let window {
            translation = touch.location(in: window).y - originY
        } else {
            translation = 0
        }
        originY = nil
        coordinator?.onEnded(translation, cancelled)
    }
}

struct MicControl: UIViewRepresentable {
    var action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    func makeUIView(context: Context) -> MicControlView {
        let view = MicControlView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: MicControlView, context: Context) {
        context.coordinator.action = action
        uiView.coordinator = context.coordinator
    }

    final class Coordinator {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
    }
}

final class MicControlView: UIControl {
    var coordinator: MicControl.Coordinator?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        addTarget(self, action: #selector(fire), for: .touchUpInside)
        let secondary = UITapGestureRecognizer(target: self, action: #selector(fire))
        secondary.buttonMaskRequired = .secondary
        secondary.cancelsTouchesInView = false
        addGestureRecognizer(secondary)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func fire() {
        coordinator?.action()
    }
}
