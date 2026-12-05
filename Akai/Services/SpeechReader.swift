import Foundation
import AVFoundation

@MainActor
final class ServerSpeechReader {
    static let audioFormat = "pcm"

    private let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var observer: NSObjectProtocol?
    private var task: Task<Void, Never>?
    private var completion: ((Bool) -> Void)?
    private var generation = 0
    private var pending = 0
    private var played = false
    private var streamDone = false
    private var remainder = Data()

    var isActive: Bool {
        completion != nil
    }

    func read(_ text: String, client: HubClient, voice: SpeechVoice, completion: @escaping (Bool) -> Void) {
        stop()
        let current = generation
        self.completion = completion
        let stream = client.speechSay(text: text, voice: voice, format: Self.audioFormat)
        task = Task { [weak self] in
            do {
                for try await data in stream {
                    guard let self, current == self.generation else { return }
                    self.enqueue(data, generation: current)
                }
            } catch {}
            self?.streamEnded(current)
        }
    }

    func stop() {
        generation += 1
        task?.cancel()
        task = nil
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        observer = nil
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        completion = nil
        pending = 0
        played = false
        streamDone = false
        remainder = Data()
    }

    private func enqueue(_ data: Data, generation current: Int) {
        var bytes = remainder
        bytes.append(data)
        let usable = bytes.count - bytes.count % 2
        remainder = usable < bytes.count ? Data(bytes.suffix(1)) : Data()
        guard usable > 0, let buffer = Self.buffer(Data(bytes.prefix(usable)), format: format) else { return }
        guard let player = start() else {
            finish()
            return
        }
        pending += 1
        played = true
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { @Sendable [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.bufferPlayed(current)
                }
            }
        }
    }

    private func start() -> AVAudioPlayerNode? {
        if let player, let engine, engine.isRunning {
            return player
        }
        guard engine == nil else { return nil }
#if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? session.setActive(true)
#endif
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            return nil
        }
        player.play()
        self.engine = engine
        self.player = player
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.finish()
            }
        }
        return player
    }

    private func bufferPlayed(_ current: Int) {
        guard current == generation else { return }
        pending = max(pending - 1, 0)
        check()
    }

    private func streamEnded(_ current: Int) {
        guard current == generation else { return }
        streamDone = true
        check()
    }

    private func check() {
        guard streamDone, pending == 0 else { return }
        finish()
    }

    private func finish() {
        let completion = completion
        let played = played
        stop()
#if os(iOS)
        if played {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
#endif
        completion?(played)
    }

    private static func buffer(_ data: Data, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let frames = data.count / 2
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        data.withUnsafeBytes { raw in
            for index in 0..<frames {
                channel[index] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self))) / 32768
            }
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        return buffer
    }
}
