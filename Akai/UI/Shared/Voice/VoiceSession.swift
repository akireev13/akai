import Foundation
import SwiftUI
import AVFoundation
#if os(iOS)
import UIKit
#endif

@MainActor
@Observable
final class VoiceSession {
    enum Phase: Equatable {
        case starting
        case listening
        case transcribing
        case thinking
        case speaking
        case failed
    }

    private(set) var phase: Phase = .starting
    private(set) var isMuted = false
    private(set) var transcript = ""
    private(set) var caption = ""
    private(set) var inputLevel: Float = 0
    private(set) var outputLevel: Float = 0
    private(set) var errorMessage: String?
    private(set) var startedAt = Date()
    private(set) var needsChat = false

    private let conversations: ConversationStore
    @ObservationIgnored private var io: SpeechAudioIO?
    @ObservationIgnored private var dictation: DictationEngine?
    @ObservationIgnored private var output: SpeechOutput?
    @ObservationIgnored private var speechAuthorized = false
    @ObservationIgnored private var serverSpeech = false
    @ObservationIgnored private var speechFormat = "mp3"
    @ObservationIgnored private var listening = VoiceActivityDetector()
    @ObservationIgnored private var bargeIn = VoiceActivityDetector.bargeIn
    @ObservationIgnored private var listeningSince = Date()
    @ObservationIgnored private var lastPartial: Date?
    @ObservationIgnored private var quickFailures = 0
    @ObservationIgnored private var assistantID: String?
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var finishing: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var ended = false
    @ObservationIgnored private var stream: ServerStreamingDictation?
    @ObservationIgnored private var streamFailed = false
    @ObservationIgnored private var streamReopens = 0
    @ObservationIgnored private var speechActive = false
    @ObservationIgnored private var turnStart = 0
    @ObservationIgnored private var turnFinals: [Int: String] = [:]
    @ObservationIgnored private var turnDraft: DictationSegment?
    @ObservationIgnored private var turnAudioStart: Double = 0
    @ObservationIgnored private var reopenTask: Task<Void, Never>?
    @ObservationIgnored private var streamOpenedAt = Date()

    init(conversations: ConversationStore) {
        self.conversations = conversations
    }

    var isActive: Bool {
        phase == .speaking || phase == .thinking
    }

    func start() async {
        guard !ended else { return }
        phase = .starting
        errorMessage = nil
        startedAt = Date()
        streamFailed = false
        streamReopens = 0
        quickFailures = 0
        await SpeechSynthesizer.shared.stopSpeaking()
        do {
            speechAuthorized = try await DictationEngines.prepare()
        } catch {
            fail(error)
            return
        }
        await prepareSpeech()
        guard !ended else { return }
        let io = SpeechAudioIO(voiceProcessing: true, playback: true)
        io.onLevel = { @Sendable [weak self] level, duration in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.heard(level, duration)
                }
            }
        }
        io.onOutputLevel = { @Sendable [weak self] level in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.spoke(level)
                }
            }
        }
        io.onRestart = { @Sendable [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.audioRestarted()
                }
            }
        }
        io.onFailure = { @Sendable [weak self] error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.audioFailed(error)
                }
            }
        }
        do {
            try io.start()
        } catch {
            io.stop()
            fail(error)
            return
        }
        self.io = io
        observe()
#if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = true
#endif
        listen(preroll: false)
    }

    private func openStream() {
        guard !streamFailed, stream == nil, reopenTask == nil, let made = DictationEngines.makeStream(pause: 1000) else { return }
        made.isMuted = isMuted
        made.onSpeech = { [weak self, weak made] active, at in
            guard let self, let made, self.stream === made else { return }
            self.streamSpeech(active, at: at)
        }
        made.onSegment = { [weak self, weak made] segment in
            guard let self, let made, self.stream === made else { return }
            self.streamSegment(segment)
        }
        made.onEnded = { [weak self, weak made] result in
            guard let self, let made, self.stream === made else { return }
            self.streamEnded(result)
        }
        do {
            try made.start()
        } catch {
            streamFailed = true
            return
        }
        stream = made
        streamOpenedAt = Date()
        speechActive = false
        turnStart = 0
        turnAudioStart = 0
        turnFinals = [:]
        turnDraft = nil
        if phase == .listening {
            transcript = ""
        }
    }

    private func closeStream() {
        reopenTask?.cancel()
        reopenTask = nil
        let old = stream
        stream = nil
        speechActive = false
        old?.cancel()
    }

    private func attachStream() {
        guard let stream, let io else { return }
        io.attach({ @Sendable buffer in
            stream.append(buffer)
        }, preroll: false)
    }

    private func streamSpeech(_ active: Bool, at: Double?) {
        guard !ended else { return }
        streamReopens = 0
        speechActive = active
        guard !isMuted else { return }
        if active {
            if phase == .speaking {
                interrupt(preroll: false)
                if let at {
                    turnAudioStart = min(turnAudioStart, at - 0.5)
                }
            }
        } else if phase == .listening, turnDraft == nil, !turnText.isEmpty {
            endStreamTurn()
        }
    }

    private func streamSegment(_ segment: DictationSegment) {
        streamReopens = 0
        guard !ended, phase == .listening, !isMuted else { return }
        let known = turnDraft?.index == segment.index || turnFinals[segment.index] != nil
        if !known {
            if let start = segment.start {
                guard start >= turnAudioStart else { return }
            } else {
                guard segment.index >= turnStart else { return }
            }
        }
        if segment.isFinal {
            turnFinals[segment.index] = segment.text
            if turnDraft?.index == segment.index {
                turnDraft = nil
            }
        } else {
            turnDraft = segment
        }
        var parts = [turnText]
        if let turnDraft, !turnDraft.text.isEmpty {
            parts.append(turnDraft.text)
        }
        transcript = parts.filter { !$0.isEmpty }.joined(separator: " ")
        if segment.isFinal, !speechActive, turnDraft == nil, !turnText.isEmpty {
            endStreamTurn()
        }
    }

    private var turnText: String {
        turnFinals.keys.sorted().compactMap { key in
            let text = turnFinals[key] ?? ""
            return text.isEmpty ? nil : text
        }
        .joined(separator: " ")
    }

    private func endStreamTurn() {
        let text = turnText
        turnStart = max(turnStart, (turnFinals.keys.max() ?? -1) + 1)
        turnFinals = [:]
        turnDraft = nil
        guard !text.isEmpty else { return }
        transcript = text
        send(text)
    }

    private func streamEnded(_ result: Result<String, Error>) {
        guard !ended else { return }
        let error: Error?
        if case .failure(let failure) = result {
            error = failure
        } else {
            error = nil
        }
        stream = nil
        speechActive = false
        io?.detach()
        if Date().timeIntervalSince(streamOpenedAt) > 30 {
            streamReopens = 0
        }
        if let failure = error as? StreamingDictationError, case .replaced = failure {
            errorMessage = StreamingDictationError.replaced.localizedDescription
            streamFailed = true
        } else if streamReopens < 3 {
            streamReopens += 1
            let delay = UInt64(1 << (streamReopens - 1)) * 1_000_000_000
            reopenTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: delay)
                guard let self, !Task.isCancelled, !self.ended else { return }
                self.reopenTask = nil
                self.streamReopened()
            }
            if phase == .listening {
                transcript = ""
                turnFinals = [:]
                turnDraft = nil
            }
            return
        } else {
            streamFailed = true
        }
        streamReopened()
    }

    private func streamReopened() {
        openStream()
        if stream != nil {
            attachStream()
            if phase == .listening {
                listen(preroll: false)
            }
        } else if phase == .listening {
            listen(preroll: true)
        }
    }

    private func audioFailed(_ error: Error) {
        guard !ended, phase != .failed else { return }
        fail(error)
    }

    func retry() {
        guard phase == .failed, !ended else { return }
        teardownAudio()
        Task {
            await start()
        }
    }

    func end() {
        guard !ended else { return }
        ended = true
        teardownAudio()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
#if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
#endif
    }

    private func teardownAudio() {
        watcher?.cancel()
        watcher = nil
        finishing?.cancel()
        finishing = nil
        output?.stop()
        output = nil
        dictation?.cancel()
        dictation = nil
        closeStream()
        io?.stop()
        io = nil
        inputLevel = 0
        outputLevel = 0
    }

    func toggleMute() {
        Haptics.shared.mediumTap()
        isMuted.toggle()
        stream?.isMuted = isMuted
        if isMuted {
            inputLevel = 0
            if phase == .listening {
                dictation?.cancel()
                dictation = nil
                if stream == nil {
                    io?.detach()
                }
                transcript = ""
                turnFinals = [:]
                turnDraft = nil
            }
        } else if phase == .listening {
            listen(preroll: false)
        }
    }

    func interrupt(preroll: Bool = false) {
        guard isActive, !ended else { return }
        watcher?.cancel()
        watcher = nil
        finishing?.cancel()
        finishing = nil
        output?.stop()
        output = nil
        if conversations.isRunning {
            conversations.stopGenerate()
        }
        listen(preroll: preroll)
    }

    private func prepareSpeech() async {
        guard let client = AccountStore.shared.client else { return }
        await SpeechCapabilities.shared.refresh(client)
        guard SpeechCapabilities.shared.flag("hub_speech") == true,
              let settings = try? await client.speechSettings(), settings.available else {
            serverSpeech = false
            return
        }
        serverSpeech = true
        if settings.formats.contains("mp3") || settings.formats.isEmpty {
            speechFormat = "mp3"
        } else if settings.formats.contains("pcm") {
            speechFormat = "pcm"
        }
    }

    private func observe() {
        guard observers.isEmpty else { return }
#if os(iOS)
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            MainActor.assumeIsolated {
                self?.interruption(raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)))
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.resumeAudio()
            }
        })
#endif
    }

#if os(iOS)
    private func interruption(_ type: AVAudioSession.InterruptionType?) {
        guard !ended, let type else { return }
        switch type {
        case .began:
            pauseAudio()
        case .ended:
            resumeAudio()
        @unknown default:
            break
        }
    }
#endif

    private func pauseAudio() {
        watcher?.cancel()
        watcher = nil
        output?.stop()
        output = nil
        finishing?.cancel()
        finishing = nil
        dictation?.cancel()
        dictation = nil
        io?.detach()
        closeStream()
        if phase != .failed {
            phase = .listening
        }
    }

    private func resumeAudio() {
        guard !ended, let io, phase != .failed else { return }
        if io.isEngineRunning {
            if phase == .listening, stream == nil, reopenTask == nil, dictation == nil, !streamFailed {
                listen(preroll: false)
            }
            return
        }
#if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(true, options: .notifyOthersOnDeactivation)
#endif
        pauseAudio()
        io.restart()
        listen(preroll: false)
    }

    private func audioRestarted() {
        guard !ended, phase != .failed, output != nil || finishing != nil else { return }
        pauseAudio()
        listen(preroll: false)
    }

    private func heard(_ level: Float, _ duration: Double) {
        guard !ended else { return }
        guard !isMuted else {
            inputLevel = 0
            return
        }
        inputLevel = VoiceActivityDetector.normalized(level)
        guard stream == nil else { return }
        switch phase {
        case .listening:
            guard dictation != nil else { return }
            if listening.process(level: level, duration: duration) == .started {
                dictation?.noteSpeech()
            }
            checkEndOfUtterance()
        case .speaking:
            if bargeIn.process(level: level, duration: duration) == .started {
                interrupt(preroll: true)
            }
        default:
            break
        }
    }

    private func spoke(_ level: Float) {
        guard !ended else { return }
        outputLevel = phase == .speaking ? VoiceActivityDetector.normalized(level) : 0
    }

    private func checkEndOfUtterance() {
        let now = Date()
        let partialsQuiet = lastPartial.map { now.timeIntervalSince($0) >= 1.2 } ?? true
        if listening.heardSpeech, !listening.isSpeaking, listening.trailingSilence >= 1.2, partialsQuiet {
            endUtterance()
        } else if !transcript.isEmpty, !listening.isSpeaking, let lastPartial, now.timeIntervalSince(lastPartial) >= 2 {
            endUtterance()
        } else if now.timeIntervalSince(listeningSince) > 90, listening.heardSpeech || !transcript.isEmpty {
            endUtterance()
        } else if !listening.heardSpeech, transcript.isEmpty, now.timeIntervalSince(listeningSince) > 50 {
            listen(preroll: true)
        }
    }

    private func listen(preroll: Bool) {
        guard !ended, let io else { return }
        dictation?.cancel()
        dictation = nil
        listening.reset()
        bargeIn.reset()
        lastPartial = nil
        listeningSince = Date()
        transcript = ""
        caption = ""
        outputLevel = 0
        phase = .listening
        if stream == nil {
            openStream()
        }
        if let stream {
            turnStart = max(turnStart, stream.nextSegment)
            turnAudioStart = stream.audioTime
            turnFinals = [:]
            turnDraft = nil
            attachStream()
            return
        }
        io.detach()
        if reopenTask != nil {
            return
        }
        guard !isMuted else { return }
        do {
            let engine = try DictationEngines.make(speechAuthorized: speechAuthorized, allowStreaming: false)
            engine.onPartial = { [weak self, weak engine] text in
                guard let self, let engine, self.dictation === engine, self.phase == .listening else { return }
                self.transcript = text
                self.lastPartial = Date()
            }
            engine.onEnded = { [weak self, weak engine] result in
                guard let self, let engine else { return }
                self.dictationEnded(engine, result)
            }
            try engine.start()
            dictation = engine
            io.attach({ @Sendable buffer in
                engine.append(buffer)
            }, preroll: preroll)
        } catch {
            fail(error)
        }
    }

    private func dictationEnded(_ engine: DictationEngine, _ result: Result<String, Error>) {
        guard dictation === engine, phase == .listening, !ended else { return }
        if case .success(let text) = result, !text.isEmpty {
            transcript = text
            quickFailures = 0
            endUtterance()
            return
        }
        if Date().timeIntervalSince(listeningSince) < 2 {
            quickFailures += 1
        } else {
            quickFailures = 0
        }
        if quickFailures >= 3 {
            fail(DictationError.unavailable)
        } else {
            listen(preroll: true)
        }
    }

    private func endUtterance() {
        guard phase == .listening, let engine = dictation else { return }
        io?.detach()
        dictation = nil
        phase = engine.kind == .serverBatch ? .transcribing : .thinking
        let partial = transcript
        finishing = Task { [weak self] in
            var text = ""
            var failure: Error?
            do {
                text = try await engine.finish()
            } catch is CancellationError {
                return
            } catch {
                failure = error
            }
            guard let self, !Task.isCancelled, !self.ended else { return }
            self.finishing = nil
            if text.isEmpty {
                text = partial
            }
            if text.isEmpty {
                if let failure, engine.kind == .serverBatch {
                    self.errorMessage = failure.localizedDescription
                }
                self.listen(preroll: false)
                return
            }
            self.quickFailures = 0
            self.transcript = text
            self.send(text)
        }
    }

    private func send(_ text: String) {
        if conversations.isRunning {
            conversations.stopGenerate()
        }
        guard conversations.send(text: text, voice: true) else {
            errorMessage = String(localized: "Could not send what you said. Try again.")
            listen(preroll: false)
            return
        }
        errorMessage = nil
        assistantID = conversations.messages.last(where: { !$0.isUser })?.id
        phase = .thinking
        caption = ""
        bargeIn.reset()
        output = makeOutput(device: !serverSpeech, skip: 0)
        watch()
    }

    private func makeOutput(device: Bool, skip: Int) -> SpeechOutput? {
        guard let io else { return nil }
        let made: SpeechOutput
        if !device, let client = AccountStore.shared.client {
            made = ServerSpeechOutput(client: client, io: io, format: speechFormat)
        } else {
            made = DeviceSpeechOutput(io: io, skipCharacters: skip)
        }
        made.onStart = { [weak self, weak made] in
            guard let self, let made, self.output === made, self.phase == .thinking else { return }
            self.phase = .speaking
        }
        made.onCaption = { [weak self, weak made] text in
            guard let self, let made, self.output === made else { return }
            self.caption = text
        }
        made.onFinish = { [weak self, weak made] result in
            guard let self, let made else { return }
            self.outputFinished(made, result)
        }
        return made
    }

    private var assistant: ChatMessage? {
        guard let assistantID else { return nil }
        return conversations.messages.last(where: { $0.id == assistantID })
    }

    private func watch() {
        watcher?.cancel()
        watcher = Task { [weak self] in
            var begun = false
            while !Task.isCancelled {
                guard let self, !self.ended else { return }
                guard let message = self.assistant else {
                    self.answerLost()
                    return
                }
                if message.prompts.contains(where: \.isOpen) {
                    self.output?.stop()
                    self.output = nil
                    self.watcher = nil
                    self.needsChat = true
                    return
                }
                if !begun, let runID = message.runID {
                    begun = true
                    self.output?.begin(runID: runID)
                }
                self.output?.update(answer: message.content, done: message.done)
                if message.done {
                    if case .error(let text) = self.conversations.conversationState {
                        self.errorMessage = text
                    }
                    if !begun, self.output is ServerSpeechOutput {
                        self.output?.stop()
                        self.output = self.makeOutput(device: true, skip: 0)
                        self.output?.update(answer: message.content, done: true)
                    }
                    self.watcher = nil
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    private func answerLost() {
        watcher = nil
        output?.stop()
        output = nil
        if isActive {
            listen(preroll: false)
        }
    }

    private func outputFinished(_ finished: SpeechOutput, _ result: SpeechOutputResult) {
        guard finished === output, !ended else { return }
        switch result {
        case .finished:
            output = nil
            watcher?.cancel()
            watcher = nil
            listen(preroll: false)
        case .failed(let error):
            if let speechError = error as? SpeechServiceError {
                if speechError.isPermanent {
                    serverSpeech = false
                }
                if case .speech(let code) = speechError, code == "speech_limit" {
                    errorMessage = speechError.localizedDescription
                }
            }
            let skip = finished.spokenCharacters
            output = makeOutput(device: true, skip: skip)
            if let message = assistant {
                output?.update(answer: message.content, done: message.done)
            } else {
                output?.update(answer: "", done: true)
            }
        }
    }

    private func fail(_ error: Error) {
        teardownAudio()
        errorMessage = error.localizedDescription
        phase = .failed
    }
}
