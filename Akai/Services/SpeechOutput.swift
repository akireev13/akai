import Foundation
import AVFoundation

enum SpeechOutputResult {
    case finished
    case failed(Error)
}

@MainActor
protocol SpeechOutput: AnyObject {
    var onStart: (() -> Void)? { get set }
    var onCaption: ((String) -> Void)? { get set }
    var onFinish: ((SpeechOutputResult) -> Void)? { get set }
    var spokenCharacters: Int { get }
    var hasStarted: Bool { get }
    func begin(runID: String)
    func update(answer: String, done: Bool)
    func stop()
}

@MainActor
final class ServerSpeechOutput: SpeechOutput {
    var onStart: (() -> Void)?
    var onCaption: ((String) -> Void)?
    var onFinish: ((SpeechOutputResult) -> Void)?
    private(set) var spokenCharacters = 0
    private(set) var hasStarted = false

    private let client: HubClient
    private let io: SpeechAudioIO
    private let format: String
    private let voice: SpeechVoice
    private var task: Task<Void, Never>?
    private var captions = SpeechCaptions()
    private var pending = 0
    private var streamDone = false
    private var failure: Error?
    private var stopped = false
    private var finished = false

    init(client: HubClient, io: SpeechAudioIO, format: String) {
        self.client = client
        self.io = io
        self.format = format
        self.voice = SpeechVoices.shared.voice
    }

    func begin(runID: String) {
        guard task == nil, !stopped else { return }
        task = Task { [weak self] in
            await self?.stream(runID)
        }
    }

    func update(answer: String, done: Bool) {}

    private func stream(_ runID: String) async {
        do {
            for try await event in client.speechEvents(runID: runID, format: format, voice: voice) {
                if Task.isCancelled || stopped {
                    return
                }
                switch event.event {
                case "speech.chunk":
                    enqueue(event)
                case "speech.done":
                    streamDone = true
                    check()
                    return
                case "speech.error":
                    failure = SpeechServiceError.speech(event.code ?? "provider_failed")
                    streamDone = true
                    check()
                    return
                default:
                    continue
                }
            }
            streamDone = true
            check()
        } catch {
            if Task.isCancelled || stopped {
                return
            }
            if case HubError.server(_, let code, _) = error, let code {
                failure = SpeechServiceError.speech(code)
            } else {
                failure = error
            }
            streamDone = true
            check()
        }
    }

    private func enqueue(_ event: HubSpeechEvent) {
        let text = event.text ?? ""
        guard let audio = event.audio, let data = Data(base64Encoded: audio),
              let buffer = SpeechAudioDecoder.decode(data, format: event.format ?? format) else {
            spokenCharacters += text.count
            return
        }
        pending += 1
        if let caption = captions.scheduled(text, newSentence: true) {
            onCaption?(caption)
        }
        if !hasStarted {
            hasStarted = true
            onStart?()
        }
        io.play(buffer) { @Sendable [weak self] in
            MainActor.assumeIsolated {
                self?.played()
            }
        }
    }

    private func played() {
        guard !stopped else { return }
        pending = max(pending - 1, 0)
        let (finished, next) = captions.played()
        if let finished {
            spokenCharacters += finished.count
        }
        if let next {
            onCaption?(next)
        }
        check()
    }

    private func check() {
        guard streamDone, pending == 0, !finished, !stopped else { return }
        finished = true
        if let failure {
            onFinish?(.failed(failure))
        } else {
            onFinish?(.finished)
        }
    }

    func stop() {
        stopped = true
        task?.cancel()
        task = nil
        captions.removeAll()
        pending = 0
        io.stopPlayback()
    }
}

@MainActor
final class DeviceSpeechOutput: NSObject, SpeechOutput, AVSpeechSynthesizerDelegate {
    var onStart: (() -> Void)?
    var onCaption: ((String) -> Void)?
    var onFinish: ((SpeechOutputResult) -> Void)?
    private(set) var spokenCharacters = 0
    private(set) var hasStarted = false

    private let io: SpeechAudioIO
    private let synthesizer = AVSpeechSynthesizer()
    private var chunker = SpeechChunker()
    private var captions = SpeechCaptions()
    private var queue: [String] = []
    private var skip: Int
    private var writing: String?
    private var writtenBuffers = 0
    private var pending = 0
    private var answerDone = false
    private var stopped = false
    private var finished = false
    private var direct = false
    private var generation = 0
    private var watchdog: Task<Void, Never>?

    init(io: SpeechAudioIO, skipCharacters: Int = 0) {
        self.io = io
        self.skip = skipCharacters
        super.init()
        synthesizer.delegate = self
    }

    func begin(runID: String) {}

    func update(answer: String, done: Bool) {
        guard !stopped else { return }
        for sentence in chunker.feed(answer, final: done) {
            if skip > 0 {
                skip -= sentence.count
                spokenCharacters += sentence.count
                continue
            }
            queue.append(sentence)
        }
        if done {
            answerDone = true
        }
        pump()
        check()
    }

    private func utterance(for text: String) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        if let identifier = SpeechSynthesizer.shared.getVoiceIdentifier(for: text), let voice = AVSpeechSynthesisVoice(identifier: identifier) {
            utterance.voice = voice
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: text.range(of: "\\p{Cyrillic}", options: .regularExpression) != nil ? "ru-RU" : "en-US")
        }
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        return utterance
    }

    private func pump() {
        guard writing == nil, !stopped, !queue.isEmpty else { return }
        let text = queue.removeFirst()
        writing = text
        writtenBuffers = 0
        if direct {
            if let caption = captions.scheduled(text, newSentence: true) {
                onCaption?(caption)
            }
            synthesizer.speak(utterance(for: text))
            return
        }
        generation += 1
        let current = generation
        synthesizer.write(utterance(for: text)) { @Sendable [weak self] buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.received(pcm, text: text, generation: current)
                }
            }
        }
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            self?.writeStalled(current, text: text)
        }
    }

    private func writeStalled(_ current: Int, text: String) {
        guard current == generation, writing == text, writtenBuffers == 0, !stopped else { return }
        generation += 1
        synthesizer.stopSpeaking(at: .immediate)
        direct = true
        writing = nil
        queue.insert(text, at: 0)
        pump()
    }

    private func received(_ buffer: AVAudioPCMBuffer, text: String, generation current: Int) {
        guard current == generation, !stopped else { return }
        if buffer.frameLength == 0 {
            watchdog?.cancel()
            writing = nil
            if writtenBuffers == 0 {
                spokenCharacters += text.count
            }
            pump()
            check()
            return
        }
        let first = writtenBuffers == 0
        writtenBuffers += 1
        pending += 1
        if let caption = captions.scheduled(text, newSentence: first) {
            onCaption?(caption)
        }
        if !hasStarted {
            hasStarted = true
            onStart?()
        }
        io.play(buffer) { @Sendable [weak self] in
            MainActor.assumeIsolated {
                self?.played(current)
            }
        }
    }

    private func played(_ current: Int) {
        guard !stopped else { return }
        pending = max(pending - 1, 0)
        let (finished, next) = captions.played()
        if let finished {
            spokenCharacters += finished.count
        }
        if let next {
            onCaption?(next)
        }
        check()
    }

    private func check() {
        guard answerDone, queue.isEmpty, writing == nil, pending == 0, !finished, !stopped else { return }
        finished = true
        onFinish?(.finished)
    }

    func stop() {
        stopped = true
        generation += 1
        watchdog?.cancel()
        queue = []
        captions.removeAll()
        pending = 0
        writing = nil
        synthesizer.stopSpeaking(at: .immediate)
        io.stopPlayback()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard self.direct, !self.hasStarted else { return }
                self.hasStarted = true
                self.onStart?()
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.directFinished()
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {}

    private func directFinished() {
        guard direct, !stopped, writing != nil else { return }
        writing = nil
        let (finished, next) = captions.played()
        if let finished {
            spokenCharacters += finished.count
        }
        if let next {
            onCaption?(next)
        }
        pump()
        check()
    }
}
