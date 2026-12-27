import AVFoundation
import MediaPlayer
import SwiftUI

/// Native playback: local files + direct streams background-play via
/// AVAudioSession .playback + `audio` background mode. YouTube embeds are
/// foreground-only (platform limit) and handled by YouTubeEmbedView.
final class PlayerEngine: ObservableObject {
    @Published var queue: [Track] = []
    @Published var index: Int = 0
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var shuffle = false
    @Published var repeatMode: RepeatMode = .off
    var repeatOne: Bool { repeatMode == .one }
    /// Exposed for AVPlayerLayer video rendering in Now Playing.
    var avPlayer: AVPlayer { player }
    var isVideoCurrent: Bool { current?.isVideo == true && youtubeTrack == nil }
    @Published var youtubeTrack: Track? = nil   // non-nil => embed mode

    private var player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    var current: Track? { queue.indices.contains(index) ? queue[index] : nil }

    init() {
        configureSession()
        configureRemoteCommands()
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] t in
            guard let self else { return }
            self.currentTime = t.seconds.isFinite ? t.seconds : 0
            if let d = self.player.currentItem?.duration.seconds, d.isFinite { self.duration = d }
            self.updateNowPlaying()
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
        ) { [weak self] _ in self?.advance(auto: true) }
    }

    private func configureSession() {
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, mode: .default)
            try s.setActive(true)
        } catch { print("audio session: \(error)") }
    }

    func play(_ tracks: [Track], startAt: Int = 0) {
        queue = tracks
        index = startAt
        startCurrent()
    }

    func playOne(_ track: Track) { play([track]) }

    func playNext(_ track: Track) {
        if queue.isEmpty { playOne(track); return }
        queue.insert(track, at: min(index + 1, queue.count))
    }
    func addToQueue(_ track: Track) {
        if queue.isEmpty { playOne(track); return }
        queue.append(track)
    }
    func removeFromQueue(at offsets: IndexSet) {
        for i in offsets.sorted(by: >) where queue.indices.contains(i) && i != index {
            queue.remove(at: i)
            if i < index { index -= 1 }
        }
    }
    func moveInQueue(from: IndexSet, to: Int) {
        let currentID = current?.id
        queue.move(fromOffsets: from, toOffset: to)
        if let currentID, let i = queue.firstIndex(where: { $0.id == currentID }) { index = i }
    }
    func jump(to i: Int) {
        guard queue.indices.contains(i) else { return }
        index = i; startCurrent()
    }
    func cycleRepeat() {
        repeatMode = repeatMode == .off ? .all : repeatMode == .all ? .one : .off
    }

    private func startCurrent() {
        guard let track = current else { return }
        currentTime = 0
        duration = track.duration
        if let file = track.localFilename {
            youtubeTrack = nil
            let url = LibraryStore.mediaDir.appendingPathComponent(file)
            load(url: url, track: track)
        } else if let yt = track.youtubeID {
            // Full track via official embed, foreground only.
            player.pause()
            var t = track; t.youtubeID = yt
            youtubeTrack = t
            isPlaying = true
            updateNowPlaying()
        } else if let s = track.streamURL, let url = URL(string: s) {
            youtubeTrack = nil
            load(url: url, track: track)
        }
    }

    private func load(url: URL, track: Track) {
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        player.play()
        isPlaying = true
        updateNowPlaying()
        loadArtwork(track)
    }

    func toggle() {
        if youtubeTrack != nil { isPlaying.toggle(); return } // embed view observes
        if isPlaying { player.pause() } else { configureSession(); player.play() }
        isPlaying.toggle()
        updateNowPlaying()
    }

    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        currentTime = seconds
    }

    func next() { advance(auto: false) }
    func previous() {
        if currentTime > 3 { seek(to: 0); return }
        guard !queue.isEmpty else { return }
        index = (index - 1 + queue.count) % queue.count
        startCurrent()
    }

    private func advance(auto: Bool) {
        guard !queue.isEmpty else { return }
        if auto && repeatMode == .one { startCurrent(); return }
        if shuffle && queue.count > 1 {
            var n = index
            while n == index { n = Int.random(in: 0..<queue.count) }
            index = n
        } else if index + 1 < queue.count {
            index += 1
        } else if auto && repeatMode == .off {
            isPlaying = false; updateNowPlaying(); return
        } else {
            index = 0
        }
        startCurrent()
    }

    // MARK: Now Playing / lock screen

    private var artwork: MPMediaItemArtwork?
    private func loadArtwork(_ track: Track) {
        artwork = nil
        guard let s = track.artworkURL, let url = URL(string: s) else { return }
        Task {
            if let (data, _) = try? await URLSession.shared.data(from: url),
               let img = UIImage(data: data) {
                await MainActor.run {
                    self.artwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                    self.updateNowPlaying()
                }
            }
        }
    }

    private func updateNowPlaying() {
        guard let track = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func configureRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            guard let self, !self.isPlaying else { return .success }
            self.toggle(); return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            guard let self, self.isPlaying else { return .success }
            self.toggle(); return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in self?.next(); return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in self?.previous(); return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(to: e.positionTime); return .success
        }
    }
}
