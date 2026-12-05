//
//  SpeechService.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 26/05/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import Foundation
import AVFoundation
import SwiftUI


class SpeechSynthesizerDelegate: NSObject, AVSpeechSynthesizerDelegate {
    var onSpeechFinished: (() -> Void)?
    var onSpeechStart: (() -> Void)?
    
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onSpeechFinished?()
    }
    
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        onSpeechStart?()
    }
    
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didReceiveError error: Error, for utterance: AVSpeechUtterance, at characterIndex: UInt) {
        print("Speech synthesis error: \(error)")
    }
}

@MainActor final class SpeechSynthesizer: NSObject, ObservableObject {
    static let shared = SpeechSynthesizer()
    private let synthesizer = AVSpeechSynthesizer()
    private let delegate = SpeechSynthesizerDelegate()
    private let reader = ServerSpeechReader()
    private var request = 0
    
    @Published var isSpeaking = false
    @Published var voices: [AVSpeechSynthesisVoice] = []
    
    override init() {
        super.init()
        synthesizer.delegate = delegate
        fetchVoices()
    }
    
    func getVoiceIdentifier(for text: String) -> String? {
        let language = text.range(of: "\\p{Cyrillic}", options: .regularExpression) != nil ? "ru" : "en"
        let stored = UserDefaults.standard.string(forKey: "voiceIdentifier")
        if let voice = voices.first(where: { $0.identifier == stored }), voice.language.hasPrefix(language) {
            return voice.identifier
        }
        if let voice = voices.first(where: { $0.language.hasPrefix(language) }) {
            return voice.identifier
        }
        if let voice = voices.first(where: { $0.identifier == stored }) {
            return voice.identifier
        }
        return voices.first?.identifier
    }
    
    var lastCancelation: (()->Void)? = {}
    
    func speak(text: String, onFinished: @escaping () -> Void = {}) async {
        request += 1
        let current = request
        if let client = AccountStore.shared.client, await Self.serverSpeaks(client), current == request {
            read(text, client: client, onFinished: onFinished)
            return
        }
        guard current == request else { return }
        if reader.isActive {
            reader.stop()
            lastCancelation?()
        }
        speakOnDevice(text: text, onFinished: onFinished)
    }

    private static func serverSpeaks(_ client: HubClient) async -> Bool {
        await SpeechCapabilities.shared.refresh(client)
        return SpeechCapabilities.shared.flag("hub_speech") == true && SpeechVoices.shared.available != false
    }

    private func read(_ text: String, client: HubClient, onFinished: @escaping () -> Void) {
        if reader.isActive {
            lastCancelation?()
        }
        synthesizer.stopSpeaking(at: .immediate)
        lastCancelation = onFinished
        withAnimation {
            isSpeaking = true
        }
        reader.read(text, client: client, voice: SpeechVoices.shared.voice) { [weak self] played in
            guard let self else { return }
            if played || !self.speakOnDevice(text: text, onFinished: onFinished) {
                withAnimation {
                    self.isSpeaking = false
                }
                onFinished()
            }
        }
    }

    @discardableResult
    private func speakOnDevice(text: String, onFinished: @escaping () -> Void) -> Bool {
        guard let voiceIdentifier = getVoiceIdentifier(for: text) else {
            print("could not find identifier")
            return false
        }
        
        print("selected", voiceIdentifier)
        
#if os(iOS)
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
            try audioSession.setActive(true)
        } catch let error {
            print("❓", error.localizedDescription)
        }
#endif
        
        lastCancelation = onFinished
        delegate.onSpeechFinished = {
            withAnimation {
                self.isSpeaking = false
            }
            onFinished()
        }
        delegate.onSpeechStart = {
            withAnimation {
                self.isSpeaking = true
            }
        }
        
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(identifier: voiceIdentifier)
        utterance.rate = 0.5
        synthesizer.speak(utterance)
        return true
    }
    
    func stopSpeaking() async {
        request += 1
        withAnimation {
            isSpeaking = false
        }
        reader.stop()
        lastCancelation?()
        synthesizer.stopSpeaking(at: .immediate)
    }
    
    
    func fetchVoices() {
        let voices = AVSpeechSynthesisVoice.speechVoices().sorted { (firstVoice: AVSpeechSynthesisVoice, secondVoice: AVSpeechSynthesisVoice) -> Bool in
            return firstVoice.quality.rawValue > secondVoice.quality.rawValue
        }
        
        /// prevent state refresh if there are no new elements
        let diff = self.voices.elementsEqual(voices, by: { $0.identifier == $1.identifier })
        if diff {
            return
        }
        
        DispatchQueue.main.async {
            self.voices = voices
        }
    }
}
