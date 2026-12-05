//
//  SpeechRecogniser.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 21/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import Foundation
import AVFoundation

@MainActor
final class SpeechRecognizer: ObservableObject {
    enum State: Equatable {
        case idle
        case starting
        case recording
        case transcribing
    }

    @Published private(set) var state: State = .idle
    private(set) var transcript = ""
    @Published private(set) var notice: String?
    private(set) var level: Float = 0

    private var io: SpeechAudioIO?
    private var engine: DictationEngine?
    private var finishing: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var activity = VoiceActivityDetector()
    private var onUpdate: ((String) -> Void)?

    var isActive: Bool {
        state != .idle
    }

    var usesServer: Bool {
        engine.map { $0.kind == .serverBatch } ?? false
    }

    func start(onUpdate: @escaping (String) -> Void) async -> Bool {
        guard state == .idle else { return false }
        state = .starting
        transcript = ""
        self.onUpdate = onUpdate
        var made: DictationEngine?
        var opened: SpeechAudioIO?
        do {
            await SpeechSynthesizer.shared.stopSpeaking()
            let speechAuthorized = try await DictationEngines.prepare()
            guard state == .starting else { return false }
            let engine = try DictationEngines.make(speechAuthorized: speechAuthorized)
            made = engine
            let io = SpeechAudioIO(voiceProcessing: false, playback: false)
            opened = io
            engine.onPartial = { [weak self] text in
                guard let self, self.state == .recording else { return }
                self.transcript = text
                self.onUpdate?(text)
            }
            engine.onEnded = { [weak self] result in
                self?.ended(result)
            }
            activity.reset()
            io.onLevel = { @Sendable [weak self] level, duration in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.heard(level: level, duration: duration)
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
            try engine.start()
            io.attach({ @Sendable buffer in
                engine.append(buffer)
            }, preroll: false)
            try io.start()
            self.engine = engine
            self.io = io
            state = .recording
            return true
        } catch {
            made?.cancel()
            opened?.stop()
            state = .idle
            show(error)
            return false
        }
    }

    private func heard(level: Float, duration: Double) {
        guard state == .recording else { return }
        self.level = VoiceActivityDetector.normalized(level)
        if activity.process(level: level, duration: duration) == .started {
            engine?.noteSpeech()
        }
    }

    private func ended(_ result: Result<String, Error>) {
        guard state == .recording else { return }
        switch result {
        case .success(let text):
            if !text.isEmpty {
                transcript = text
                onUpdate?(text)
            }
        case .failure(let error):
            if !(error is CancellationError) {
                show(error)
            }
        }
        stopAudio()
        engine = nil
        state = .idle
    }

    private func audioFailed(_ error: Error) {
        guard state == .recording else { return }
        cancel()
        show(error)
    }

    func stop() {
        guard state == .recording, let engine else {
            if state == .starting {
                state = .idle
            }
            return
        }
        stopAudio()
        state = .transcribing
        finishing = Task { [weak self] in
            do {
                let text = try await engine.finish()
                guard let self, !Task.isCancelled else { return }
                if !text.isEmpty {
                    self.transcript = text
                    self.onUpdate?(text)
                } else if engine.kind != .appleSpeech {
                    self.show(DictationError.nothingRecognised)
                }
            } catch is CancellationError {
            } catch {
                self?.show(error)
            }
            guard let self, !Task.isCancelled else { return }
            self.engine = nil
            self.finishing = nil
            self.state = .idle
        }
    }

    func cancel() {
        finishing?.cancel()
        finishing = nil
        engine?.cancel()
        engine = nil
        stopAudio()
        state = .idle
    }

    private func stopAudio() {
        io?.detach()
        io?.stop()
        io = nil
        level = 0
    }

    private func show(_ error: Error) {
        notice = error.localizedDescription
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }
}
