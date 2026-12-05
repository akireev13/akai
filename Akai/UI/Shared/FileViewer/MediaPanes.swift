import SwiftUI
import AVKit
import AVFoundation
import Observation

@MainActor
@Observable
final class AudioPlayback {
    let player: AVPlayer
    private(set) var isPlaying = false
    private(set) var duration: Double = 0
    var position: Double = 0
    var isScrubbing = false
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?

    init(url: URL) {
        player = AVPlayer(url: url)
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                self?.tick(time)
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.finished()
            }
        }
        statusObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            let playing = player.timeControlStatus != .paused
            Task { @MainActor in
                self?.isPlaying = playing
            }
        }
    }

    func toggle() {
        if isPlaying {
            player.pause()
            return
        }
#if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
#endif
        if duration > 0, position >= duration - 0.05 {
            player.seek(to: .zero)
        }
        player.play()
    }

    func seek(to seconds: Double) {
        position = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func stop() {
        player.pause()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        statusObservation = nil
    }

    private func tick(_ time: CMTime) {
        if let seconds = player.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 {
            duration = seconds
        }
        guard !isScrubbing else { return }
        let seconds = time.seconds
        if seconds.isFinite {
            position = max(0, seconds)
        }
    }

    private func finished() {
        position = duration
        isPlaying = false
    }

    static func timeText(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0).rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let rest = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, rest)
        }
        return String(format: "%d:%02d", minutes, rest)
    }
}

struct AudioPlayerPane: View {
    let file: ChatAttachment
    let url: URL
    @State private var playback: AudioPlayback?

    var body: some View {
        VStack(spacing: 20) {
            Text(verbatim: file.emoji)
                .appFont(size: Metrics.type(48))
                .scaledFrame(width: 112, height: 112)
                .background(Circle().fill(Palette.containerHighest))

            Text(verbatim: file.name)
                .appFont(size: Metrics.type(16), weight: .semibold)
                .foregroundStyle(Palette.text)
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)

            if let playback {
                AudioControls(playback: playback)
            } else {
                ProgressView()
            }
        }
        .padding(24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if playback == nil {
                playback = AudioPlayback(url: url)
            }
        }
        .onDisappear {
            playback?.stop()
            playback = nil
        }
    }
}

private struct AudioControls: View {
    @Bindable var playback: AudioPlayback

    var body: some View {
        VStack(spacing: 8) {
            Slider(
                value: $playback.position,
                in: 0...max(playback.duration, 0.1),
                onEditingChanged: { editing in
                    playback.isScrubbing = editing
                    if !editing {
                        playback.seek(to: playback.position)
                    }
                }
            )
            .tint(Palette.primary)
            .disabled(playback.duration <= 0)

            HStack {
                Text(verbatim: AudioPlayback.timeText(playback.position))
                Spacer()
                Text(verbatim: "-" + AudioPlayback.timeText(max(0, playback.duration - playback.position)))
            }
            .appFont(size: Metrics.type(13), weight: .semibold)
            .foregroundStyle(Palette.secondaryText.opacity(0.7))
            .monospacedDigit()

            Button(action: playback.toggle) {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .appFont(size: Metrics.type(22), weight: .semibold)
                    .foregroundStyle(Palette.onPrimary)
                    .scaledFrame(width: Metrics.type(56), height: Metrics.type(56))
                    .background(Circle().fill(Palette.primary))
                    .contentShape(Circle())
            }
            .buttonStyle(PrimaryDiscStyle())
            .accessibilityLabel(playback.isPlaying ? Text("Pause") : Text("Play"))
            .padding(.top, 8)
        }
    }
}

struct VideoPlayerPane: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .onAppear {
            if player == nil {
#if os(iOS)
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
#endif
                player = AVPlayer(url: url)
            }
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}
