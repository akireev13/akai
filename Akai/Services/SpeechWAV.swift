import Foundation

enum SpeechWAV {
    static func encode(pcm16 samples: Data, sampleRate: Int, channels: Int = 1) -> Data {
        var data = Data(capacity: 44 + samples.count)
        let byteRate = sampleRate * channels * 2
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + samples.count), to: &data)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16), to: &data)
        append(UInt16(1), to: &data)
        append(UInt16(channels), to: &data)
        append(UInt32(sampleRate), to: &data)
        append(UInt32(byteRate), to: &data)
        append(UInt16(channels * 2), to: &data)
        append(UInt16(16), to: &data)
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(samples.count), to: &data)
        data.append(samples)
        return data
    }

    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }
}
