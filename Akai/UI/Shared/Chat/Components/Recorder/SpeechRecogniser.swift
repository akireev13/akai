//
//  SpeechRecogniser.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 21/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import Foundation
import AVFoundation
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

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
    @Published var failure: DictationFailure?
    private(set) var level: Float = 0

    private var io: SpeechAudioIO?
    private var engine: DictationEngine?
    private var finishing: Task<Void, Never>?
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
        if case DictationError.nothingRecognised = error {
            return
        }
        failure = DictationFailure(error)
    }
}

struct DictationFailure: Identifiable, Equatable {
    enum Setting: Equatable {
        case microphone
        case speechRecognition
    }

    let id = UUID()
    let title: String
    let message: String
    let setting: Setting?

    init(_ error: Error) {
        switch error {
        case DictationError.microphoneDenied:
            title = String(localized: "Microphone access is off")
            setting = .microphone
        case DictationError.unavailable:
            title = String(localized: "Dictation is unavailable")
            setting = .speechRecognition
        case DictationError.noMicrophone:
            title = String(localized: "Dictation is unavailable")
            setting = nil
        default:
            title = String(localized: "Could not transcribe")
            setting = nil
        }
        message = error.localizedDescription
    }

    var openSettingsTitle: String {
#if os(macOS)
        String(localized: "Open System Settings")
#else
        String(localized: "Open Settings")
#endif
    }

    func openSettings() {
#if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
#elseif os(macOS)
        let pane = setting == .speechRecognition ? "Privacy_SpeechRecognition" : "Privacy_Microphone"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
#endif
    }
}
