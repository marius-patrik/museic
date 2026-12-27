import Foundation

struct Track: Identifiable, Codable, Equatable, Hashable {
    var id: String
    var title: String
    var artist: String
    var album: String = ""
    var artworkURL: String? = nil
    var duration: Double = 0
    var streamURL: String? = nil      // preview or direct stream
    var source: String = "local"       // deezer | itunes | local
    var localFilename: String? = nil
    var youtubeID: String? = nil
    var magnet: String? = nil
    var sourceURL: String? = nil      // canonical catalogue/provider page

    var isLocal: Bool { localFilename != nil }
    var isVideo: Bool {
        let exts = ["mp4","mov","m4v","mkv","webm"]
        if let f = localFilename { return exts.contains((f as NSString).pathExtension.lowercased()) }
        if let u = streamURL { return exts.contains((u as NSString).pathExtension.lowercased()) }
        return false
    }
    var accessLabel: String {
        if isLocal { return isVideo ? "Local video · full" : "Local · full" }
        if youtubeID != nil { return "YouTube · full" }
        switch source {
        case "deezer", "itunes": return "30s preview"
        case "audius": return "Audius · full"
        case "archive": return "Archive · full"
        case "radio": return "Radio · live"
        case "podcast": return "Podcast · full"
        case "openverse": return "Openverse · full"
        case "jamendo": return "Jamendo · full"
        default: return "Stream · full"
        }
    }
    var durationText: String {
        guard duration > 0 else { return "" }
        let s = Int(duration.rounded())
        return "\(s / 60):\(String(format: "%02d", s % 60))"
    }
    var matchKey: String { "\(artist.lowercased())|\(title.lowercased())" }

    /// Canonical page for "Open in Browser": YouTube watch page when matched,
    /// else the catalogue/provider page. Generic link only.
    func canonicalURL(youtubeID override: String? = nil) -> URL? {
        if let vid = override ?? youtubeID, !vid.isEmpty {
            return URL(string: "https://www.youtube.com/watch?v=\(vid)")
        }
        if let sourceURL, let url = URL(string: sourceURL) { return url }
        // Derive for tracks stored before sourceURL existed.
        let parts = id.split(separator: ":", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "deezer": return URL(string: "https://www.deezer.com/track/\(parts[1])")
        case "itunes": return URL(string: "https://music.apple.com/cz/song/\(parts[1])")
        default: return nil
        }
    }

    /// Web search for this track — fallback when there's no YouTube
    /// match (or no canonical page at all). Engine from Settings.
    func webSearchURL(engine: SearchEngine = .current) -> URL? {
        let query = [artist, title]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !query.isEmpty else { return nil }
        var components = URLComponents(string: engine.baseURL)
        components?.queryItems = [URLQueryItem(name: engine.queryParameter, value: query)]
        return components?.url
    }
}

/// Search engine for "Search on Web", chosen in Settings
/// (@AppStorage "searchEngine", persisted in UserDefaults).
enum SearchEngine: String, CaseIterable, Identifiable {
    case google, duckduckgo, bing, youtube
    var id: String { rawValue }
    var label: String {
        switch self {
        case .google: return "Google"
        case .duckduckgo: return "DuckDuckGo"
        case .bing: return "Bing"
        case .youtube: return "YouTube"
        }
    }
    var baseURL: String {
        switch self {
        case .google: return "https://www.google.com/search"
        case .duckduckgo: return "https://duckduckgo.com/"
        case .bing: return "https://www.bing.com/search"
        case .youtube: return "https://www.youtube.com/results"
        }
    }
    var queryParameter: String { self == .youtube ? "search_query" : "q" }
    /// Persisted choice, Google when unset/unknown.
    static var current: SearchEngine {
        SearchEngine(rawValue: UserDefaults.standard.string(forKey: "searchEngine") ?? "") ?? .google
    }
}

struct Playlist: Identifiable, Codable {
    var id: String = UUID().uuidString
    var name: String
    var trackIDs: [String] = []
}


struct ArtistInfo: Identifiable, Hashable {
    var id: String          // deezer:<id> or itunes:<id>
    var name: String
    var artworkURL: String? = nil
    var fans: Int = 0
    var sourceURL: String? = nil
}

struct AlbumInfo: Identifiable, Hashable {
    var id: String
    var title: String
    var artist: String
    var artworkURL: String? = nil
    var year: String = ""
    var trackCount: Int = 0
    var recordType: String = "album"   // album | single | ep
    var sourceURL: String? = nil
}

enum RepeatMode: String, CaseIterable {
    case off, all, one
    var label: String { rawValue.capitalized }
}
