import AVFoundation
import Foundation

final class LibraryStore: ObservableObject {
    @Published var localTracks: [Track] = []
    @Published var liked: [Track] = []
    @Published var playlists: [Playlist] = []
    @Published var magnets: [String: String] = [:]   // matchKey -> magnet

    static var mediaDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Media", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    init() { reload(); loadPersisted() }

    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: Self.mediaDir, includingPropertiesForKeys: nil)) ?? []
        let audioExts = ["mp3", "m4a", "aac", "wav", "flac", "mp4", "mov"]
        localTracks = files
            .filter { audioExts.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { url in
                let name = url.deletingPathExtension().lastPathComponent
                let parts = name.components(separatedBy: " - ")
                return Track(
                    id: "local:\(url.lastPathComponent)",
                    title: parts.count > 1 ? parts[1] : name,
                    artist: parts.count > 1 ? parts[0] : "Unknown Artist",
                    source: "local",
                    localFilename: url.lastPathComponent)
            }
        Task { await fillDurations() }
    }

    private func fillDurations() async {
        for i in localTracks.indices {
            guard let f = localTracks[i].localFilename else { continue }
            let asset = AVURLAsset(url: Self.mediaDir.appendingPathComponent(f))
            if let d = try? await asset.load(.duration), d.seconds.isFinite {
                let idx = i; let secs = d.seconds
                await MainActor.run { if self.localTracks.indices.contains(idx) { self.localTracks[idx].duration = secs } }
            }
        }
    }

    func importFiles(_ urls: [URL]) {
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let dest = Self.mediaDir.appendingPathComponent(url.lastPathComponent)
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.copyItem(at: url, to: dest)
        }
        reload()
    }

    func delete(_ track: Track) {
        guard let f = track.localFilename else { return }
        try? FileManager.default.removeItem(at: Self.mediaDir.appendingPathComponent(f))
        reload()
    }

    // MARK: Liked / playlists / magnets (UserDefaults JSON)

    func isLiked(_ t: Track) -> Bool { liked.contains { $0.matchKey == t.matchKey } }
    func toggleLike(_ t: Track) {
        if isLiked(t) { liked.removeAll { $0.matchKey == t.matchKey } } else { liked.append(t) }
        persist()
    }

    func createPlaylist(name: String, adding track: Track? = nil) {
        var p = Playlist(name: name)
        if let track { p.trackIDs = [track.id]; if !isLiked(track) { liked.append(track) } }
        playlists.append(p); persist()
    }

    func add(_ track: Track, to playlist: Playlist) {
        guard let i = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        if !playlists[i].trackIDs.contains(track.id) { playlists[i].trackIDs.append(track.id) }
        if !isLiked(track) { liked.append(track) }
        persist()
    }
    func tracks(in playlist: Playlist) -> [Track] {
        let pool = localTracks + liked
        return playlist.trackIDs.compactMap { id in pool.first { $0.id == id } }
    }
    func attachMagnet(_ magnet: String, to track: Track) {
        magnets[track.matchKey] = magnet; persist()
    }

    private func loadPersisted() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "liked"),
           let v = try? JSONDecoder().decode([Track].self, from: data) { liked = v }
        if let data = d.data(forKey: "playlists"),
           let v = try? JSONDecoder().decode([Playlist].self, from: data) { playlists = v }
        magnets = d.dictionary(forKey: "magnets") as? [String: String] ?? [:]
    }

    private func persist() {
        let d = UserDefaults.standard
        if let data = try? JSONEncoder().encode(liked) { d.set(data, forKey: "liked") }
        if let data = try? JSONEncoder().encode(playlists) { d.set(data, forKey: "playlists") }
        d.set(magnets, forKey: "magnets")
    }
}
