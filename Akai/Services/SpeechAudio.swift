import Foundation
import AVFoundation

final class SpeechLock: @unchecked Sendable {
    private let lock = NSLock()

    func run<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}

final class SpeechAudioIO: @unchecked Sendable {
    static let captureFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    static let playbackFormat = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!

    let voiceProcessing: Bool
    let playback: Bool
    var onLevel: ((Float, Double) -> Void)?
    var onOutputLevel: ((Float) -> Void)?
    var onRestart: (() -> Void)?
    var onFailure: ((Error) -> Void)?

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let lock = SpeechLock()
    private var consumer: ((AVAudioPCMBuffer) -> Void)?
    private var preroll: [AVAudioPCMBuffer] = []
    private var prerollFrames: AVAudioFrameCount = 0
    private let prerollLimit: AVAudioFrameCount = 16000
    private var converter: AVAudioConverter?
    private var outputConverters: [String: AVAudioConverter] = [:]
    private var generation = 0
    private var observers: [NSObjectProtocol] = []
    private var attached = false
    private(set) var isRunning = false

    var isEngineRunning: Bool {
        engine.isRunning
    }

    init(voiceProcessing: Bool, playback: Bool) {
        self.voiceProcessing = voiceProcessing
        self.playback = playback
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func start() throws {
        guard !isRunning else { return }
#if os(iOS)
        let session = AVAudioSession.sharedInstance()
        if voiceProcessing {
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth, .duckOthers])
        } else {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        }
        try session.setActive(true, options: .notifyOthersOnDeactivation)
#endif
        try startEngine()
        if observers.isEmpty {
            observers.append(NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                self?.restart()
            })
        }
    }

    private func startEngine() throws {
        let input = engine.inputNode
        if voiceProcessing, !input.isVoiceProcessingEnabled {
            try? input.setVoiceProcessingEnabled(true)
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw DictationError.noMicrophone
        }
        let converter = AVAudioConverter(from: format, to: Self.captureFormat)
        lock.run {
            self.converter = converter
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.capture(buffer)
        }
        if playback {
            if !attached {
                engine.attach(player)
                attached = true
            }
            engine.connect(player, to: engine.mainMixerNode, format: Self.playbackFormat)
            engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
                guard let self else { return }
                self.onOutputLevel?(Self.level(of: buffer))
            }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            if playback {
                engine.mainMixerNode.removeTap(onBus: 0)
            }
            throw error
        }
        if playback {
            player.play()
        }
        isRunning = true
    }

    private func stopEngine() {
        engine.inputNode.removeTap(onBus: 0)
        if playback {
            engine.mainMixerNode.removeTap(onBus: 0)
            player.stop()
        }
        engine.stop()
        isRunning = false
    }

    func restart() {
        guard isRunning else { return }
        lock.run {
            generation += 1
        }
        stopEngine()
        do {
            try startEngine()
        } catch {
            onFailure?(error)
            return
        }
        onRestart?()
    }

    func stop() {
        guard isRunning else { return }
        lock.run {
            consumer = nil
            preroll = []
            prerollFrames = 0
            generation += 1
        }
        stopEngine()
        if voiceProcessing {
            try? engine.inputNode.setVoiceProcessingEnabled(false)
        }
#if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
#endif
    }

    func attach(_ consumer: @escaping (AVAudioPCMBuffer) -> Void, preroll includePreroll: Bool) {
        lock.run {
            if includePreroll {
                for buffer in preroll {
                    consumer(buffer)
                }
            }
            self.consumer = consumer
        }
    }

    func detach() {
        lock.run {
            consumer = nil
        }
    }

    private func capture(_ buffer: AVAudioPCMBuffer) {
        let level = Self.level(of: buffer)
        let duration = Double(buffer.frameLength) / max(buffer.format.sampleRate, 1)
        let converted = convertCapture(buffer)
        let consumer: ((AVAudioPCMBuffer) -> Void)? = lock.run {
            if let converted {
                preroll.append(converted)
                prerollFrames += converted.frameLength
                while prerollFrames > prerollLimit, preroll.count > 1 {
                    prerollFrames -= preroll.removeFirst().frameLength
                }
            }
            return self.consumer
        }
        onLevel?(level, duration)
        if let converted {
            consumer?(converted)
        }
    }

    private func convertCapture(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let converter = lock.run({ self.converter }) else { return nil }
        let ratio = Self.captureFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: Self.captureFormat, frameCapacity: capacity) else { return nil }
        var provided = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            if provided {
                outStatus.pointee = .noDataNow
                return nil
            }
            provided = true
            outStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, error == nil, output.frameLength > 0 else { return nil }
        return output
    }

    func play(_ buffer: AVAudioPCMBuffer, completion: @escaping () -> Void) {
        guard playback, isRunning, engine.isRunning, let output = convertPlayback(buffer) else {
            DispatchQueue.main.async(execute: completion)
            return
        }
        let scheduled = lock.run { generation }
        if !player.isPlaying {
            player.play()
        }
        player.scheduleBuffer(output, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self, self.lock.run({ self.generation }) == scheduled else { return }
            DispatchQueue.main.async(execute: completion)
        }
    }

    func stopPlayback() {
        guard playback else { return }
        let converters: [AVAudioConverter] = lock.run {
            generation += 1
            return Array(outputConverters.values)
        }
        player.stop()
        for converter in converters {
            converter.reset()
        }
        if isRunning, engine.isRunning {
            player.play()
        }
    }

    private func convertPlayback(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let target = Self.playbackFormat
        if buffer.format == target {
            return buffer
        }
        let format = buffer.format
        let key = "\(format.sampleRate)-\(format.channelCount)-\(format.commonFormat.rawValue)-\(format.isInterleaved)"
        let converter: AVAudioConverter? = lock.run {
            if let existing = outputConverters[key] {
                return existing
            }
            let made = AVAudioConverter(from: format, to: target)
            outputConverters[key] = made
            return made
        }
        guard let converter else { return nil }
        let ratio = target.sampleRate / format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var provided = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            if provided {
                outStatus.pointee = .noDataNow
                return nil
            }
            provided = true
            outStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, error == nil, output.frameLength > 0 else { return nil }
        return output
    }

    static func level(of buffer: AVAudioPCMBuffer) -> Float {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return -120 }
        var sum: Float = 0
        if let data = buffer.floatChannelData {
            let samples = data[0]
            let stride = buffer.format.isInterleaved ? Int(buffer.format.channelCount) : 1
            for index in 0..<frames {
                let value = samples[index * stride]
                sum += value * value
            }
        } else if let data = buffer.int16ChannelData {
            let samples = data[0]
            let stride = buffer.format.isInterleaved ? Int(buffer.format.channelCount) : 1
            for index in 0..<frames {
                let value = Float(samples[index * stride]) / 32768
                sum += value * value
            }
        } else {
            return -120
        }
        let rms = (sum / Float(frames)).squareRoot()
        return 20 * log10(max(rms, 0.000001))
    }

    static func data(of buffer: AVAudioPCMBuffer) -> Data {
        guard let samples = buffer.int16ChannelData else { return Data() }
        return Data(bytes: samples[0], count: Int(buffer.frameLength) * MemoryLayout<Int16>.size)
    }
}

enum SpeechAudioDecoder {
    static func decode(_ data: Data, format: String) -> AVAudioPCMBuffer? {
        if format == "pcm" {
            return pcm(data)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("akai-speech-\(UUID().uuidString).\(format)")
        defer {
            try? FileManager.default.removeItem(at: url)
        }
        do {
            try data.write(to: url)
            let file = try AVAudioFile(forReading: url)
            let frames = AVAudioFrameCount(max(file.length, 0))
            guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames) else { return nil }
            try file.read(into: buffer)
            return buffer.frameLength > 0 ? buffer : nil
        } catch {
            return nil
        }
    }

    private static func pcm(_ data: Data) -> AVAudioPCMBuffer? {
        let frames = data.count / 2
        guard frames > 0,
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24000, channels: 1, interleaved: true),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let target = buffer.int16ChannelData else { return nil }
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            memcpy(target[0], base, frames * 2)
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        return buffer
    }
}
