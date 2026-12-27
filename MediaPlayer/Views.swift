import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: Shared

struct Artwork: View {
    let url: String?
    var size: CGFloat = 48
    var body: some View {
        Group {
            if let url, let u = URL(string: url) {
                AsyncImage(url: u) { img in
                    img.resizable().aspectRatio(contentMode: .fill)
                } placeholder: { placeholder }
            } else { placeholder }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.12))
    }
    private var placeholder: some View {
        ZStack {
            Color(white: 0.14)
            Image(systemName: "music.note").foregroundStyle(.secondary)
        }
    }
}

struct TrackRow: View {
    let track: Track
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var library: LibraryStore
    @AppStorage("density") var density = 1
    @State private var showMagnet = false
    @State private var magnetText = ""
    @State private var showNewPlaylist = false
    @State private var playlistName = ""

    var body: some View {
        HStack(spacing: 12) {
            Artwork(url: track.artworkURL)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).lineLimit(1)
                Text("\(track.artist) · \(track.accessLabel)")
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if player.current?.matchKey == track.matchKey && player.isPlaying {
                Image(systemName: "speaker.wave.2.fill").foregroundStyle(.tint)
            }
            Text(track.durationText).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, density == 0 ? 2 : density == 2 ? 10 : 6)
        .contentShape(Rectangle())
        .onTapGesture { playTrack() }
        .swipeActions(edge: .leading) {
            Button { library.toggleLike(track) } label: {
                Label(library.isLiked(track) ? "Unlike" : "Like",
                      systemImage: library.isLiked(track) ? "heart.slash" : "heart.fill")
            }.tint(.pink)
        }
        .contextMenu {
            Button { playTrack() } label: { Label("Play", systemImage: "play.fill") }
            Button { library.toggleLike(track) } label: {
                Label(library.isLiked(track) ? "Unlike" : "Like", systemImage: "heart")
            }
            Button { playlistName = track.artist; showNewPlaylist = true } label: {
                Label("New Playlist…", systemImage: "music.note.list")
            }
            Button { showMagnet = true } label: {
                Label("Attach Magnet…", systemImage: "link")
            }
            if let url = track.canonicalURL(youtubeID: track.youtubeID ?? YouTubeMatcher.cached(track)) {
                Button { UIApplication.shared.open(url) } label: {
                    Label("Open in Browser", systemImage: "safari")
                }
            }
            if let url = track.webSearchURL() {
                Button { UIApplication.shared.open(url) } label: {
                    Label("Search on Web", systemImage: "magnifyingglass")
                }
            }
            if track.isLocal {
                Button(role: .destructive) { library.delete(track) } label: {
                    Label("Delete File", systemImage: "trash")
                }
            }
        }
        .alert("Attach magnet", isPresented: $showMagnet) {
            TextField("magnet:?xt=…", text: $magnetText)
            Button("Attach") { library.attachMagnet(magnetText, to: track) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Stored on this entry. Native torrent download lands in a later phase; playback needs a local file meanwhile.")
        }
        .alert("New playlist", isPresented: $showNewPlaylist) {
            TextField("Name", text: $playlistName)
            Button("Create & Add") { library.createPlaylist(name: playlistName, adding: track) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func playTrack() {
        var t = track
        if t.youtubeID == nil { t.youtubeID = YouTubeMatcher.cached(t) }
        player.playOne(t)
        // Auto-match in background; upgrade preview -> full when found.
        let key = UserDefaults.standard.string(forKey: "youtubeAPIKey") ?? ""
        guard t.youtubeID == nil, !t.isLocal, !key.isEmpty else { return }
        Task {
            if let vid = await YouTubeMatcher.match(t, apiKey: key) {
                await MainActor.run {
                    var upgraded = t; upgraded.youtubeID = vid
                    if player.current?.matchKey == t.matchKey { player.playOne(upgraded) }
                }
            }
        }
    }
}

// MARK: Home

struct HomeView: View {
    @EnvironmentObject var library: LibraryStore
    var body: some View {
        NavigationStack {
            List {
                if !library.localTracks.isEmpty {
                    Section("Recently Added") {
                        ForEach(library.localTracks.suffix(10).reversed()) { TrackRow(track: $0) }
                    }
                }
                if !library.liked.isEmpty {
                    Section("Liked") {
                        ForEach(library.liked) { TrackRow(track: $0) }
                    }
                }
                if library.localTracks.isEmpty && library.liked.isEmpty {
                    ContentUnavailableView("Nothing yet", systemImage: "music.note",
                        description: Text("Search the catalogue or import files in Library."))
                }
            }
            .listStyle(.plain)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { EmptyView() } }
        }
    }
}

// MARK: Search

struct SearchView: View {
    @State private var query = ""
    @State private var results: [Track] = []
    @State private var searching = false
    @State private var searched = false

    var body: some View {
        NavigationStack {
            List {
                if searching { HStack { Spacer(); ProgressView(); Spacer() } }
                ForEach(results) { TrackRow(track: $0) }
                if searched && !searching && results.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .listStyle(.plain)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { EmptyView() } }
            .searchable(text: $query, prompt: "Songs, artists, albums")
            .onSubmit(of: .search) { Task { await runSearch() } }
        }
    }

    private func runSearch() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true; searched = true
        var found = await Providers.searchCatalogue(q)
        for i in found.indices where found[i].youtubeID == nil {
            found[i].youtubeID = YouTubeMatcher.cached(found[i])
        }
        results = found
        searching = false
        autoMatchTop(found)
    }

    /// Background auto-match so rows flip preview -> YouTube · full on their own.
    private func autoMatchTop(_ tracks: [Track]) {
        let key = UserDefaults.standard.string(forKey: "youtubeAPIKey") ?? ""
        guard !key.isEmpty else { return }
        Task {
            for track in tracks.prefix(10) where track.youtubeID == nil {
                if let vid = await YouTubeMatcher.match(track, apiKey: key) {
                    await MainActor.run {
                        if let i = results.firstIndex(where: { $0.id == track.id }) {
                            results[i].youtubeID = vid
                        }
                    }
                }
            }
        }
    }
}

// MARK: Library

struct LibraryView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlayerEngine
    @State private var importing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { importing = true } label: {
                        Label("Import Files", systemImage: "square.and.arrow.down")
                    }
                    if !library.localTracks.isEmpty {
                        Button { player.play(library.localTracks.shuffled()) } label: {
                            Label("Shuffle All", systemImage: "shuffle")
                        }
                    }
                }
                if !library.playlists.isEmpty {
                    Section("Playlists") {
                        ForEach(library.playlists) { p in
                            Label(p.name, systemImage: "music.note.list")
                        }
                    }
                }
                Section("Songs") {
                    ForEach(library.localTracks) { TrackRow(track: $0) }
                    if library.localTracks.isEmpty {
                        Text("No local files. Imported files play offline and in background.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.plain)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { EmptyView() } }
            .fileImporter(isPresented: $importing,
                          allowedContentTypes: [.audio, .movie],
                          allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { library.importFiles(urls) }
            }
        }
    }
}

// MARK: Settings

struct SettingsView: View {
    @AppStorage("youtubeAPIKey") var youtubeKey = ""
    @AppStorage("accentName") var accentName = "red"
    @AppStorage("density") var density = 1
    @AppStorage("searchEngine") var searchEngine = SearchEngine.google.rawValue

    var body: some View {
        NavigationStack {
            Form {
                Section("Layout") {
                    Picker("Accent", selection: $accentName) {
                        Text("Red").tag("red"); Text("Blue").tag("blue")
                        Text("Green").tag("green"); Text("Orange").tag("orange")
                        Text("Purple").tag("purple"); Text("White").tag("white")
                    }
                    Picker("Density", selection: $density) {
                        Text("Compact").tag(0); Text("Regular").tag(1); Text("Comfortable").tag(2)
                    }
                }
                Section("Search on Web") {
                    Picker("Search engine", selection: $searchEngine) {
                        ForEach(SearchEngine.allCases) { engine in
                            Text(engine.label).tag(engine.rawValue)
                        }
                    }
                    Text("Used by Search on Web in track menus and Now Playing.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("YouTube") {
                    SecureField("Data API key", text: $youtubeKey)
                    Text("Enables automatic full-track matching via official embed (foreground only). Local files background-play.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { EmptyView() } }
        }
    }
}

// MARK: Mini player + Now Playing

struct MiniPlayer: View {
    @EnvironmentObject var player: PlayerEngine
    @Binding var showNowPlaying: Bool
    var body: some View {
        if let track = player.current {
            HStack(spacing: 12) {
                Artwork(url: track.artworkURL, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text("\(track.artist) · \(track.accessLabel)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                }
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").font(.title3)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 8)
            .onTapGesture { showNowPlaying = true }
        }
    }
}

struct NowPlayingView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var library: LibraryStore
    @State private var scrubbing = false
    @State private var scrubValue = 0.0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let track = player.current {
                VStack(spacing: 20) {
                    if let yt = player.youtubeTrack?.youtubeID {
                        YouTubeEmbedView(videoID: yt)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text("YouTube embed · foreground only")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Artwork(url: track.artworkURL, size: 300)
                    }
                    VStack(spacing: 4) {
                        Text(track.title).font(.title3.weight(.bold)).multilineTextAlignment(.center)
                        Text(track.artist).foregroundStyle(.secondary)
                        Text(track.accessLabel).font(.caption).foregroundStyle(.secondary)
                    }
                    if player.youtubeTrack == nil {
                        VStack(spacing: 4) {
                            Slider(value: Binding(
                                get: { scrubbing ? scrubValue : player.currentTime },
                                set: { scrubValue = $0 }),
                                in: 0...max(player.duration, 1)) { editing in
                                scrubbing = editing
                                if !editing { player.seek(to: scrubValue) }
                            }
                            HStack {
                                Text(timeText(player.currentTime))
                                Spacer()
                                Text("-" + timeText(max(player.duration - player.currentTime, 0)))
                            }.font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 36) {
                        Button { player.shuffle.toggle() } label: {
                            Image(systemName: "shuffle")
                                .foregroundStyle(player.shuffle ? Color.accentColor : .secondary)
                        }
                        Button { player.previous() } label: {
                            Image(systemName: "backward.fill").font(.title)
                        }
                        Button { player.toggle() } label: {
                            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 64))
                        }
                        Button { player.next() } label: {
                            Image(systemName: "forward.fill").font(.title)
                        }
                        Button { player.repeatOne.toggle() } label: {
                            Image(systemName: "repeat.1")
                                .foregroundStyle(player.repeatOne ? Color.accentColor : .secondary)
                        }
                    }
                    HStack(spacing: 32) {
                        Button { library.toggleLike(track) } label: {
                            Image(systemName: library.isLiked(track) ? "heart.fill" : "heart")
                                .foregroundStyle(library.isLiked(track) ? .pink : .secondary)
                        }
                        if let url = track.canonicalURL(youtubeID: track.youtubeID ?? YouTubeMatcher.cached(track)) {
                            Button { UIApplication.shared.open(url) } label: {
                                Image(systemName: "safari").foregroundStyle(.secondary)
                            }
                            .accessibilityLabel("Open in Browser")
                        }
                        if let url = track.webSearchURL() {
                            Button { UIApplication.shared.open(url) } label: {
                                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            }
                            .accessibilityLabel("Search on Web")
                        }
                    }
                    Spacer()
                }
                .padding(24)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func timeText(_ s: Double) -> String {
        let v = Int(s.rounded()); return "\(v / 60):\(String(format: "%02d", v % 60))"
    }
}
