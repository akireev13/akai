import Foundation

struct VoiceActivityDetector {
    enum Event: Equatable {
        case none
        case started
        case ended
    }

    var startAfter: Double = 0.15
    var endAfter: Double = 1.2
    var margin: Float = 10
    var minimumLevel: Float = -50
    var window: Double = 1.5

    private(set) var noiseFloor: Float = -55
    private(set) var isSpeaking = false
    private(set) var heardSpeech = false
    private(set) var trailingSilence: Double = 0
    private var speechRun: Double = 0
    private var recent: [(level: Float, duration: Double)] = []
    private var recentSpan: Double = 0

    static let bargeIn = VoiceActivityDetector(startAfter: 0.3, endAfter: 0.6, margin: 15, minimumLevel: -38)

    mutating func reset() {
        isSpeaking = false
        heardSpeech = false
        trailingSilence = 0
        speechRun = 0
    }

    mutating func process(level: Float, duration: Double) -> Event {
        let level = level.isFinite ? max(level, -120) : -120
        recent.append((level, duration))
        recentSpan += duration
        while recentSpan > window, recent.count > 1 {
            recentSpan -= recent.removeFirst().duration
        }
        let quietest = recent.map(\.level).min() ?? level
        noiseFloor += (quietest - noiseFloor) * (quietest < noiseFloor ? 0.3 : 0.02)
        noiseFloor = min(max(noiseFloor, -80), -30)
        let threshold = max(noiseFloor + margin, minimumLevel)
        let loud = level > threshold
        if loud {
            speechRun += duration
            if isSpeaking {
                trailingSilence = 0
            } else if speechRun >= startAfter {
                isSpeaking = true
                heardSpeech = true
                trailingSilence = 0
                return .started
            }
        } else {
            speechRun = 0
            if heardSpeech {
                trailingSilence += duration
            }
            if isSpeaking, trailingSilence >= endAfter {
                isSpeaking = false
                return .ended
            }
        }
        return .none
    }

    static func normalized(_ level: Float) -> Float {
        guard level.isFinite else { return 0 }
        return min(max((level + 60) / 50, 0), 1)
    }
}
