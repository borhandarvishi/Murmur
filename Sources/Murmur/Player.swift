import AVFoundation
import Observation
import MurmurCore

/// Plays the selected file and tells where it is.
@Observable final class Player {
    let player = AVPlayer()
    private(set) var time = 0.0
    private(set) var isPlaying = false
    private(set) var hasPicture = false
    /// Width of the picture divided by its height.
    private(set) var aspect = 16.0 / 9
    /// macOS can play this file. ffmpeg-only formats have a transcript but no playback.
    private(set) var isPlayable = false
    var rate: Float = 1 { didSet { if isPlaying { player.rate = rate } } }

    var skipsSilences = false
    /// Set by whoever knows how long the recording is; from 0 to 1.
    var progress: Double { length > 0 ? min(time / length, 1) : 0 }
    var length = 0.0
    /// Where people speak, for skipping the rest.
    @ObservationIgnored var transcript: Transcript?

    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var observers: [Any] = []

    init() {
        observers.append(player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.moved(to: time.seconds.isFinite ? time.seconds : 0) }
        })
        observers.append(player.observe(\.timeControlStatus) { [weak self] player, _ in
            let playing = player.timeControlStatus != .paused
            Task { @MainActor in self?.isPlaying = playing }
        })
    }

    private func moved(to time: Double) {
        self.time = time
        guard skipsSilences, isPlaying, let next = transcript?.speech(after: time) else { return }
        seek(to: next)
    }

    func open(_ url: URL?) async {
        guard url != self.url else { return }
        self.url = url
        player.replaceCurrentItem(with: nil)
        (time, hasPicture, isPlayable, length, transcript) = (0, false, false, 0, nil)
        guard let url else { return }
        let asset = AVURLAsset(url: url)
        let playable = (try? await asset.load(.isPlayable)) ?? false
        let track = (try? await asset.loadTracks(withMediaType: .video))?.first
        var size = CGSize.zero
        if let track, let (natural, transform) = try? await track.load(.naturalSize, .preferredTransform) {
            size = natural.applying(transform)
        }
        guard url == self.url, playable else { return }
        (isPlayable, hasPicture) = (true, track != nil)
        if size.width != 0, size.height != 0 { aspect = abs(size.width / size.height) }
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .timeDomain  // speech stays clear at other speeds
        player.replaceCurrentItem(with: item)
    }

    func toggle() {
        guard isPlayable else { return }
        if isPlaying { return player.pause() }
        if let item = player.currentItem, item.duration.seconds - time < 0.2 { seek(to: 0) }
        player.playImmediately(atRate: rate)
    }

    func seek(to seconds: Double) {
        time = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func skip(_ seconds: Double) {
        guard isPlayable, let length = player.currentItem?.duration.seconds, length.isFinite else { return }
        seek(to: min(max(time + seconds, 0), length))
    }

    func pause() { player.pause() }
}
