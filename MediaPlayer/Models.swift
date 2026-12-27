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
    var accessLabel: String {
        if isLocal { return "Local · full" }
        if youtubeID != nil { return "YouTube · full" }
        return "30s preview"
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

    /// Google search for this track — fallback when there's no YouTube
    /// match (or no canonical page at all).
    func webSearchURL() -> URL? {
        let query = [artist, title]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !query.isEmpty else { return nil }
        var components = URLComponents(string: "https://www.google.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        return components?.url
    }
}

struct Playlist: Identifiable, Codable {
    var id: String = UUID().uuidString
    var name: String
    var trackIDs: [String] = []
}
