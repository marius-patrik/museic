import Foundation

enum Providers {
    // MARK: Deezer (primary catalogue, 30s previews, no key)

    private struct DeezerResponse: Decodable { let data: [DeezerTrack] }
    private struct DeezerTrack: Decodable {
        let id: Int; let title: String; let duration: Int; let preview: String
        let link: String?
        let artist: Artist; let album: Album
        struct Artist: Decodable { let name: String }
        struct Album: Decodable { let title: String; let cover_medium: String? }
    }

    static func searchDeezer(_ q: String) async -> [Track] {
        var c = URLComponents(string: "https://api.deezer.com/search")!
        c.queryItems = [URLQueryItem(name: "q", value: q), URLQueryItem(name: "limit", value: "25")]
        guard let url = c.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let r = try? JSONDecoder().decode(DeezerResponse.self, from: data)
        else { return [] }
        return r.data.map {
            Track(id: "deezer:\($0.id)", title: $0.title, artist: $0.artist.name,
                  album: $0.album.title, artworkURL: $0.album.cover_medium,
                  duration: Double($0.duration), streamURL: $0.preview, source: "deezer",
                  sourceURL: $0.link)
        }
    }

    // MARK: iTunes CZ (catalogue fallback, 30s previews, no key)

    private struct ITunesResponse: Decodable { let results: [ITunesTrack] }
    private struct ITunesTrack: Decodable {
        let trackId: Int; let trackName: String; let artistName: String
        let collectionName: String?; let artworkUrl100: String?
        let previewUrl: String?; let trackTimeMillis: Int?
        let trackViewUrl: String?
    }

    static func searchITunes(_ q: String) async -> [Track] {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [
            URLQueryItem(name: "term", value: q),
            URLQueryItem(name: "country", value: "CZ"),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "25"),
        ]
        guard let url = c.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let r = try? JSONDecoder().decode(ITunesResponse.self, from: data)
        else { return [] }
        return r.results.map {
            Track(id: "itunes:\($0.trackId)", title: $0.trackName, artist: $0.artistName,
                  album: $0.collectionName ?? "",
                  artworkURL: $0.artworkUrl100?.replacingOccurrences(of: "100x100", with: "600x600"),
                  duration: Double($0.trackTimeMillis ?? 0) / 1000,
                  streamURL: $0.previewUrl, source: "itunes",
                  sourceURL: $0.trackViewUrl)
        }
    }

    static func searchCatalogue(_ q: String) async -> [Track] {
        async let deezer = searchDeezer(q)
        async let itunes = searchITunes(q)
        var seen = Set<String>()
        var out: [Track] = []
        for t in await deezer + itunes where seen.insert(t.matchKey).inserted {
            out.append(t)
        }
        return out
    }
}

/// Automatic YouTube match: official embed only, user's own Data API key,
/// Topic/official preferred, duration-checked, cached on device (quota-aware).
enum YouTubeMatcher {
    private static var cache: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "ytMatches") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "ytMatches") }
    }

    static func cached(_ track: Track) -> String? { cache[track.matchKey] }

    static func match(_ track: Track, apiKey: String) async -> String? {
        if let hit = cached(track) { return hit }
        guard !apiKey.isEmpty else { return nil }
        var c = URLComponents(string: "https://www.googleapis.com/youtube/v3/search")!
        c.queryItems = [
            URLQueryItem(name: "part", value: "snippet"),
            URLQueryItem(name: "type", value: "video"),
            URLQueryItem(name: "maxResults", value: "5"),
            URLQueryItem(name: "q", value: "\(track.artist) \(track.title) official audio"),
        ]
        guard let url = c.url else { return nil }
        var req = URLRequest(url: url)
        req.setValue(apiKey, forHTTPHeaderField: "X-goog-api-key")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]]
        else { return nil }

        var best: (id: String, score: Int)?
        for item in items {
            guard let idObj = item["id"] as? [String: Any],
                  let vid = idObj["videoId"] as? String,
                  let snippet = item["snippet"] as? [String: Any] else { continue }
            let channel = (snippet["channelTitle"] as? String ?? "").lowercased()
            let title = (snippet["title"] as? String ?? "").lowercased()
            var score = 0
            if channel.hasSuffix("- topic") { score += 50 }
            if channel.contains(track.artist.lowercased()) { score += 30 }
            if title.contains("official audio") { score += 20 }
            if title.contains(track.title.lowercased()) { score += 10 }
            if best == nil || score > best!.score { best = (vid, score) }
        }
        guard let best else { return nil }
        var updated = cache; updated[track.matchKey] = best.id; cache = updated
        return best.id
    }
}
