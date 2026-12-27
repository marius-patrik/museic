import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AVKit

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
        .swipeActions(edge: .trailing) {
            Button { player.playNext(track) } label: {
                Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }.tint(.indigo)
            Button { player.addToQueue(track) } label: {
                Label("Queue", systemImage: "text.append")
            }.tint(.teal)
        }
        .contextMenu {
            Button { playTrack() } label: { Label("Play", systemImage: "play.fill") }
            Button { library.toggleLike(track) } label: {
                Label(library.isLiked(track) ? "Unlike" : "Like", systemImage: "heart")
            }
            Button { player.playNext(track) } label: { Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") }
            Button { player.addToQueue(track) } label: { Label("Add to Queue", systemImage: "text.append") }
            ForEach(library.playlists) { pl in
                Button { library.add(track, to: pl) } label: {
                    Label("Add to \(pl.name)", systemImage: "music.note.list")
                }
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
    @State private var freeResults: [Track] = []
    @State private var artists: [ArtistInfo] = []
    @State private var albums: [AlbumInfo] = []
    @State private var searching = false
    @State private var searched = false

    var body: some View {
        NavigationStack {
            List {
                if searching { HStack { Spacer(); ProgressView(); Spacer() } }
                if !artists.isEmpty {
                    Section("Artists") {
                        ForEach(artists) { a in
                            NavigationLink(value: a) {
                                HStack(spacing: 12) {
                                    Artwork(url: a.artworkURL)
                                    VStack(alignment: .leading) {
                                        Text(a.name)
                                        if a.fans > 0 {
                                            Text("\(a.fans.formatted()) fans").font(.subheadline).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                if !results.isEmpty {
                    Section("Songs") { ForEach(results) { TrackRow(track: $0) } }
                }
                if !albums.isEmpty {
                    Section("Albums") {
                        ForEach(albums) { al in
                            NavigationLink(value: al) {
                                HStack(spacing: 12) {
                                    Artwork(url: al.artworkURL)
                                    VStack(alignment: .leading) {
                                        Text(al.title).lineLimit(1)
                                        Text(al.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                }
                if !freeResults.isEmpty {
                    Section("Free streams") { ForEach(freeResults) { TrackRow(track: $0) } }
                }
                if searched && !searching && results.isEmpty && freeResults.isEmpty && artists.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .listStyle(.plain)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { EmptyView() } }
            .navigationDestination(for: ArtistInfo.self) { ArtistView(artist: $0) }
            .navigationDestination(for: AlbumInfo.self) { AlbumView(album: $0) }
            .searchable(text: $query, prompt: "Songs, artists, albums")
            .onSubmit(of: .search) { Task { await runSearch() } }
        }
    }

    private func runSearch() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true; searched = true
        async let foundArtists = Providers.searchArtists(q)
        async let foundAlbums = Providers.searchAlbums(q)
        async let foundFree = Providers.searchFreeStreams(q)
        var found = await Providers.searchCatalogue(q)
        artists = await foundArtists
        albums = await foundAlbums
        freeResults = await foundFree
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
                            NavigationLink(value: p.id) {
                                Label("\(p.name) · \(p.trackIDs.count)", systemImage: "music.note.list")
                            }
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
            .navigationDestination(for: String.self) { id in
                if let pl = library.playlists.first(where: { $0.id == id }) {
                    PlaylistView(playlist: pl)
                }
            }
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
    @AppStorage("searchEngineURL") var searchEngineURL = ""
    @AppStorage("jamendoClientID") var jamendoID = ""
    @AppStorage("providerAudius") var pAudius = true
    @AppStorage("providerArchive") var pArchive = true
    @AppStorage("providerRadio") var pRadio = true
    @AppStorage("providerPodcasts") var pPodcasts = true
    @AppStorage("providerOpenverse") var pOpenverse = true
    @AppStorage("providerJamendo") var pJamendo = true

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
                    TextField("Search engine link", text: $searchEngineURL,
                              prompt: Text(WebSearch.defaultTemplate))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !searchEngineURL.trimmingCharacters(in: .whitespaces).isEmpty,
                       WebSearch.url(template: searchEngineURL, query: "test") == nil {
                        Text("That link doesn't look like a valid URL, so Search on Web is hidden until it's fixed.")
                            .font(.footnote).foregroundStyle(.red)
                    } else {
                        Text("Used by Search on Web in track menus and Now Playing. Put %s or {query} where the search terms go, e.g. https://duckduckgo.com/?q=%s — without a placeholder the terms are added as ?q=…")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section("Free-stream providers") {
                    Toggle("Audius", isOn: $pAudius)
                    Toggle("Internet Archive", isOn: $pArchive)
                    Toggle("Radio Browser", isOn: $pRadio)
                    Toggle("Podcasts", isOn: $pPodcasts)
                    Toggle("Openverse", isOn: $pOpenverse)
                    Toggle("Jamendo", isOn: $pJamendo)
                    SecureField("Jamendo client ID (optional)", text: $jamendoID)
                    Text("Full streams, background-playable. Jamendo needs a free client ID from devportal.jamendo.com.")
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
            .onAppear {
                // First run after presets: show the migrated/default link.
                if searchEngineURL.trimmingCharacters(in: .whitespaces).isEmpty {
                    searchEngineURL = WebSearch.currentTemplate
                }
            }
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
    @State private var showLyrics = false
    @State private var showQueue = false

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
                    } else if player.isVideoCurrent {
                        VideoPlayer(player: player.avPlayer)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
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
                        Button { player.cycleRepeat() } label: {
                            Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                                .foregroundStyle(player.repeatMode == .off ? Color.secondary : Color.accentColor)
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
                        Button { showLyrics = true } label: {
                            Image(systemName: "quote.bubble").foregroundStyle(.secondary)
                        }.accessibilityLabel("Lyrics")
                        Button { showQueue = true } label: {
                            Image(systemName: "list.bullet").foregroundStyle(.secondary)
                        }.accessibilityLabel("Queue")
                    }
                    Spacer()
                }
                .padding(24)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showLyrics) {
            if let track = player.current { LyricsView(track: track) }
        }
        .sheet(isPresented: $showQueue) { QueueView() }
    }

    private func timeText(_ s: Double) -> String {
        let v = Int(s.rounded()); return "\(v / 60):\(String(format: "%02d", v % 60))"
    }
}

// MARK: Artist / Album / Playlist / Queue / Lyrics

struct ArtistView: View {
    let artist: ArtistInfo
    @EnvironmentObject var player: PlayerEngine
    @State private var top: [Track] = []
    @State private var albums: [AlbumInfo] = []
    @State private var related: [ArtistInfo] = []
    @State private var loaded = false

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Artwork(url: artist.artworkURL, size: 180)
                    Text(artist.name).font(.title2.weight(.bold))
                    if artist.fans > 0 {
                        Text("\(artist.fans.formatted()) fans").foregroundStyle(.secondary)
                    }
                    HStack(spacing: 16) {
                        Button { if !top.isEmpty { player.play(top) } } label: {
                            Label("Play", systemImage: "play.fill")
                        }.buttonStyle(.borderedProminent).disabled(top.isEmpty)
                        Button { if !top.isEmpty { player.shuffle = true; player.play(top.shuffled()) } } label: {
                            Label("Shuffle", systemImage: "shuffle")
                        }.buttonStyle(.bordered).disabled(top.isEmpty)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)
            }
            if !loaded { HStack { Spacer(); ProgressView(); Spacer() } }
            if !top.isEmpty {
                Section("Top Songs") { ForEach(top) { TrackRow(track: $0) } }
            }
            let singles = albums.filter { $0.recordType == "single" || $0.recordType == "ep" }
            let full = albums.filter { $0.recordType != "single" && $0.recordType != "ep" }
            if !full.isEmpty {
                Section("Albums") { ForEach(full) { albumRow($0) } }
            }
            if !singles.isEmpty {
                Section("Singles & EPs") { ForEach(singles) { albumRow($0) } }
            }
            if !related.isEmpty {
                Section("Similar Artists") {
                    ForEach(related) { a in
                        NavigationLink(value: a) {
                            HStack(spacing: 12) { Artwork(url: a.artworkURL); Text(a.name) }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: AlbumInfo.self) { AlbumView(album: $0) }
        .navigationDestination(for: ArtistInfo.self) { ArtistView(artist: $0) }
        .task {
            async let t = Providers.artistTopTracks(artist)
            async let a = Providers.artistAlbums(artist)
            async let r = Providers.artistRelated(artist)
            top = await t; albums = await a; related = await r; loaded = true
            autoMatch(top)
        }
    }

    private func albumRow(_ al: AlbumInfo) -> some View {
        NavigationLink(value: al) {
            HStack(spacing: 12) {
                Artwork(url: al.artworkURL)
                VStack(alignment: .leading) {
                    Text(al.title).lineLimit(1)
                    Text([al.year, al.trackCount > 0 ? "\(al.trackCount) songs" : ""]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func autoMatch(_ tracks: [Track]) {
        let key = UserDefaults.standard.string(forKey: "youtubeAPIKey") ?? ""
        guard !key.isEmpty else { return }
        Task {
            for track in tracks.prefix(10) where track.youtubeID == nil {
                if let vid = await YouTubeMatcher.match(track, apiKey: key) {
                    await MainActor.run {
                        if let i = top.firstIndex(where: { $0.id == track.id }) { top[i].youtubeID = vid }
                    }
                }
            }
        }
    }
}

struct AlbumView: View {
    let album: AlbumInfo
    @EnvironmentObject var player: PlayerEngine
    @State private var tracks: [Track] = []
    @State private var loaded = false

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Artwork(url: album.artworkURL, size: 220)
                    Text(album.title).font(.title3.weight(.bold)).multilineTextAlignment(.center)
                    Text(album.artist).foregroundStyle(.secondary)
                    HStack(spacing: 16) {
                        Button { if !tracks.isEmpty { player.play(tracks) } } label: {
                            Label("Play", systemImage: "play.fill")
                        }.buttonStyle(.borderedProminent).disabled(tracks.isEmpty)
                        Button { if !tracks.isEmpty { player.shuffle = true; player.play(tracks.shuffled()) } } label: {
                            Label("Shuffle", systemImage: "shuffle")
                        }.buttonStyle(.bordered).disabled(tracks.isEmpty)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)
            }
            if !loaded { HStack { Spacer(); ProgressView(); Spacer() } }
            Section {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { i, track in
                    HStack(spacing: 12) {
                        Text("\(i + 1)").foregroundStyle(.secondary).frame(width: 24)
                        TrackRow(track: track)
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            tracks = await Providers.albumTracks(album)
            loaded = true
        }
    }
}

struct PlaylistView: View {
    let playlist: Playlist
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlayerEngine
    var body: some View {
        let tracks = library.tracks(in: playlist)
        List {
            Section {
                HStack(spacing: 16) {
                    Button { if !tracks.isEmpty { player.play(tracks) } } label: {
                        Label("Play", systemImage: "play.fill")
                    }.buttonStyle(.borderedProminent).disabled(tracks.isEmpty)
                    Button { if !tracks.isEmpty { player.shuffle = true; player.play(tracks.shuffled()) } } label: {
                        Label("Shuffle", systemImage: "shuffle")
                    }.buttonStyle(.bordered).disabled(tracks.isEmpty)
                }
            }
            Section {
                ForEach(tracks) { TrackRow(track: $0) }
                if tracks.isEmpty {
                    Text("Empty. Add songs from any track menu.").foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Text(playlist.name).font(.headline) } }
    }
}

struct QueueView: View {
    @EnvironmentObject var player: PlayerEngine
    @Environment(\.editMode) private var editMode
    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(player.queue.enumerated()), id: \.offset) { i, track in
                    HStack(spacing: 12) {
                        if i == player.index {
                            Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "pause.fill")
                                .foregroundStyle(.tint)
                        }
                        Artwork(url: track.artworkURL, size: 40)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(track.title).lineLimit(1)
                            Text(track.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(track.durationText).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { player.jump(to: i) }
                }
                .onDelete { player.removeFromQueue(at: $0) }
                .onMove { player.moveInQueue(from: $0, to: $1) }
                if player.queue.isEmpty {
                    Text("Queue is empty.").foregroundStyle(.secondary)
                }
            }
            .listStyle(.plain)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text("Queue").font(.headline) }
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct LyricsView: View {
    let track: Track
    @EnvironmentObject var player: PlayerEngine
    @State private var lines: [(time: Double?, text: String)] = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !loaded { ProgressView().frame(maxWidth: .infinity) }
                        if loaded && lines.isEmpty {
                            Text("No lyrics found.").foregroundStyle(.secondary)
                        }
                        ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                            Text(line.text.isEmpty ? "♪" : line.text)
                                .font(.title3.weight(isActive(i) ? .bold : .regular))
                                .foregroundStyle(isActive(i) ? Color.primary : .secondary)
                                .id(i)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
                }
                .onChange(of: activeIndex) { _, idx in
                    if let idx { withAnimation { proxy.scrollTo(idx, anchor: .center) } }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("\(track.title) · \(track.artist)").font(.headline).lineLimit(1)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            if let raw = await Providers.lyrics(for: track) {
                lines = Self.parse(raw)
            }
            loaded = true
        }
    }

    private var activeIndex: Int? {
        var idx: Int? = nil
        for (i, line) in lines.enumerated() {
            if let t = line.time, t <= player.currentTime { idx = i }
        }
        return idx
    }
    private func isActive(_ i: Int) -> Bool { activeIndex == i }

    static func parse(_ raw: String) -> [(time: Double?, text: String)] {
        raw.split(separator: "\n").map { line in
            let s = String(line)
            // [mm:ss.xx] text
            if s.hasPrefix("["), let close = s.firstIndex(of: "]") {
                let stamp = s[s.index(after: s.startIndex)..<close]
                let parts = stamp.split(separator: ":")
                if parts.count == 2, let m = Double(parts[0]), let sec = Double(parts[1]) {
                    return (m * 60 + sec, String(s[s.index(after: close)...]).trimmingCharacters(in: .whitespaces))
                }
            }
            return (nil, s)
        }
    }
}
