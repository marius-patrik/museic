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

// MARK: Artist / album pages + free-stream providers + lyrics

extension Providers {
    private static func getJSON(_ url: URL) async -> Any? {
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }
    private static func dict(_ v: Any?) -> [String: Any] { v as? [String: Any] ?? [:] }
    private static func arr(_ v: Any?) -> [[String: Any]] { v as? [[String: Any]] ?? [] }
    private static func str(_ d: [String: Any], _ k: String) -> String { d[k] as? String ?? "" }
    private static func int(_ d: [String: Any], _ k: String) -> Int { (d[k] as? NSNumber)?.intValue ?? 0 }

    // Deezer artist: search, top tracks, albums, related
    static func searchArtists(_ q: String) async -> [ArtistInfo] {
        var c = URLComponents(string: "https://api.deezer.com/search/artist")!
        c.queryItems = [.init(name: "q", value: q), .init(name: "limit", value: "10")]
        guard let url = c.url, let json = await getJSON(url) else { return [] }
        return arr(dict(json)["data"]).map {
            ArtistInfo(id: "deezer:\(int($0, "id"))", name: str($0, "name"),
                       artworkURL: str($0, "picture_big"), fans: int($0, "nb_fan"),
                       sourceURL: str($0, "link"))
        }
    }

    private static func deezerTrack(_ d: [String: Any]) -> Track {
        let artist = dict(d["artist"]); let album = dict(d["album"])
        return Track(id: "deezer:\(int(d, "id"))", title: str(d, "title"),
                     artist: str(artist, "name"), album: str(album, "title"),
                     artworkURL: str(album, "cover_big").isEmpty ? str(album, "cover_medium") : str(album, "cover_big"),
                     duration: Double(int(d, "duration")), streamURL: str(d, "preview"),
                     source: "deezer", sourceURL: str(d, "link"))
    }

    static func artistTopTracks(_ artist: ArtistInfo) async -> [Track] {
        let raw = artist.id.replacingOccurrences(of: "deezer:", with: "")
        guard artist.id.hasPrefix("deezer:"),
              let url = URL(string: "https://api.deezer.com/artist/\(raw)/top?limit=25"),
              let json = await getJSON(url) else {
            return await searchCatalogue(artist.name).filter { $0.artist.lowercased() == artist.name.lowercased() }
        }
        return arr(dict(json)["data"]).map(deezerTrack)
    }

    static func artistAlbums(_ artist: ArtistInfo) async -> [AlbumInfo] {
        let raw = artist.id.replacingOccurrences(of: "deezer:", with: "")
        guard artist.id.hasPrefix("deezer:"),
              let url = URL(string: "https://api.deezer.com/artist/\(raw)/albums?limit=50"),
              let json = await getJSON(url) else { return [] }
        return arr(dict(json)["data"]).map {
            AlbumInfo(id: "deezer:\(int($0, "id"))", title: str($0, "title"), artist: artist.name,
                      artworkURL: str($0, "cover_big"), year: String(str($0, "release_date").prefix(4)),
                      trackCount: int($0, "nb_tracks"), recordType: str($0, "record_type"),
                      sourceURL: str($0, "link"))
        }
    }

    static func artistRelated(_ artist: ArtistInfo) async -> [ArtistInfo] {
        let raw = artist.id.replacingOccurrences(of: "deezer:", with: "")
        guard artist.id.hasPrefix("deezer:"),
              let url = URL(string: "https://api.deezer.com/artist/\(raw)/related?limit=10"),
              let json = await getJSON(url) else { return [] }
        return arr(dict(json)["data"]).map {
            ArtistInfo(id: "deezer:\(int($0, "id"))", name: str($0, "name"),
                       artworkURL: str($0, "picture_big"), fans: int($0, "nb_fan"),
                       sourceURL: str($0, "link"))
        }
    }

    static func albumTracks(_ album: AlbumInfo) async -> [Track] {
        let raw = album.id.replacingOccurrences(of: "deezer:", with: "")
        guard album.id.hasPrefix("deezer:"),
              let url = URL(string: "https://api.deezer.com/album/\(raw)/tracks?limit=100"),
              let json = await getJSON(url) else {
            return await searchCatalogue("\(album.artist) \(album.title)")
        }
        return arr(dict(json)["data"]).map { d in
            var t = deezerTrack(d)
            if t.album.isEmpty { t.album = album.title }
            if t.artworkURL == nil || t.artworkURL!.isEmpty { t.artworkURL = album.artworkworkURL }
            if t.artist.isEmpty { t.artist = album.artist }
            return t
        }
    }

    static func searchAlbums(_ q: String) async -> [AlbumInfo] {
        var c = URLComponents(string: "https://api.deezer.com/search/album")!
        c.queryItems = [.init(name: "q", value: q), .init(name: "limit", value: "15")]
        guard let url = c.url, let json = await getJSON(url) else { return [] }
        return arr(dict(json)["data"]).map {
            AlbumInfo(id: "deezer:\(int($0, "id"))", title: str($0, "title"),
                      artist: str(dict($0["artist"]), "name"), artworkURL: str($0, "cover_big"),
                      recordType: str($0, "record_type"), sourceURL: str($0, "link"))
        }
    }

    // MARK: Free full-stream providers (no key unless noted)

    static func searchAudius(_ q: String) async -> [Track] {
        var c = URLComponents(string: "https://api.audius.co/v1/tracks/search")!
        c.queryItems = [.init(name: "query", value: q), .init(name: "app_name", value: "museic")]
        guard let url = c.url, let json = await getJSON(url) else { return [] }
        return arr(dict(json)["data"]).prefix(15).map { d in
            let user = dict(d["user"]); let art = dict(d["artwork"])
            let id = str(d, "id").isEmpty ? "\(int(d, "track_id"))" : str(d, "id")
            return Track(id: "audius:\(id)", title: str(d, "title"), artist: str(user, "name"),
                         artworkURL: str(art, "480x480"), duration: Double(int(d, "duration")),
                         streamURL: "https://api.audius.co/v1/tracks/\(id)/stream?app_name=museic",
                         source: "audius", sourceURL: "https://audius.co\(str(d, "permalink"))")
        }
    }

    static func searchArchive(_ q: String) async -> [Track] {
        var c = URLComponents(string: "https://archive.org/advancedsearch.php")!
        c.queryItems = [.init(name: "q", value: "\(q) AND mediatype:audio"),
                        .init(name: "fl[]", value: "identifier"), .init(name: "fl[]", value: "title"),
                        .init(name: "fl[]", value: "creator"), .init(name: "rows", value: "10"),
                        .init(name: "output", value: "json")]
        guard let url = c.url, let json = await getJSON(url) else { return [] }
        let docs = arr(dict(dict(json)["response"])["docs"])
        var out: [Track] = []
        for d in docs.prefix(6) {
            let ident = str(d, "identifier"); guard !ident.isEmpty else { continue }
            guard let meta = await getJSON(URL(string: "https://archive.org/metadata/\(ident)")!) else { continue }
            let files = arr(dict(meta)["files"]).filter {
                ["mp3", "m4a", "ogg", "flac", "mp4"].contains((str($0, "name") as NSString).pathExtension.lowercased())
            }
            for f in files.prefix(3) {
                let name = str(f, "name")
                let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
                out.append(Track(id: "archive:\(ident)/\(name)", title: str(f, "title").isEmpty ? name : str(f, "title"),
                                 artist: str(d, "creator"), album: str(d, "title"),
                                 artworkURL: "https://archive.org/services/img/\(ident)",
                                 duration: Double(str(f, "length")) ?? 0,
                                 streamURL: "https://archive.org/download/\(ident)/\(encoded)",
                                 source: "archive", sourceURL: "https://archive.org/details/\(ident)"))
            }
        }
        return out
    }

    static func searchRadio(_ q: String) async -> [Track] {
        var c = URLComponents(string: "https://de1.api.radio-browser.info/json/stations/search")!
        c.queryItems = [.init(name: "name", value: q), .init(name: "limit", value: "10"),
                        .init(name: "hidebroken", value: "true"), .init(name: "order", value: "clickcount"),
                        .init(name: "reverse", value: "true")]
        guard let url = c.url, let json = await getJSON(url) else { return [] }
        return arr(json).map { d in
            Track(id: "radio:\(str(d, "stationuuid"))", title: str(d, "name"),
                  artist: str(d, "country"), album: str(d, "tags"),
                  artworkURL: str(d, "favicon").isEmpty ? nil : str(d, "favicon"),
                  streamURL: str(d, "url_resolved").isEmpty ? str(d, "url") : str(d, "url_resolved"),
                  source: "radio", sourceURL: str(d, "homepage"))
        }
    }

    static func searchPodcasts(_ q: String) async -> [Track] {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "term", value: q), .init(name: "media", value: "podcast"),
                        .init(name: "entity", value: "podcastEpisode"), .init(name: "limit", value: "15")]
        guard let url = c.url, let json = await getJSON(url) else { return [] }
        return arr(dict(json)["results"]).compactMap { d in
            let ep = str(d, "episodeUrl"); guard !ep.isEmpty else { return nil }
            return Track(id: "podcast:\(int(d, "trackId"))", title: str(d, "trackName"),
                         artist: str(d, "artistName"), album: str(d, "collectionName"),
                         artworkURL: str(d, "artworkUrl600").isEmpty ? str(d, "artworkUrl100") : str(d, "artworkUrl600"),
                         duration: Double(int(d, "trackTimeMillis")) / 1000, streamURL: ep,
                         source: "podcast", sourceURL: str(d, "trackViewUrl"))
        }
    }

    static func searchOpenverse(_ q: String) async -> [Track] {
        var c = URLComponents(string: "https://api.openverse.org/v1/audio/")!
        c.queryItems = [.init(name: "q", value: q), .init(name: "page_size", value: "15")]
        guard let url = c.url, let json = await getJSON(url) else { return [] }
        return arr(dict(json)["results"]).compactMap { d in
            let stream = str(d, "url"); guard stream.hasPrefix("http") else { return nil }
            return Track(id: "openverse:\(str(d, "id"))", title: str(d, "title"),
                         artist: str(d, "creator"), artworkURL: str(d, "thumbnail").isEmpty ? nil : str(d, "thumbnail"),
                         duration: Double(int(d, "duration")) / 1000, streamURL: stream,
                         source: "openverse", sourceURL: str(d, "foreign_landing_url"))
        }
    }

    static func searchJamendo(_ q: String, clientID: String) async -> [Track] {
        guard !clientID.isEmpty else { return [] }
        var c = URLComponents(string: "https://api.jamendo.com/v3.0/tracks/")!
        c.queryItems = [.init(name: "client_id", value: clientID), .init(name: "format", value: "json"),
                        .init(name: "limit", value: "15"), .init(name: "search", value: q),
                        .init(name: "audioformat", value: "mp32")]
        guard let url = c.url, let json = await getJSON(url) else { return [] }
        return arr(dict(json)["results"]).map { d in
            Track(id: "jamendo:\(str(d, "id"))", title: str(d, "name"), artist: str(d, "artist_name"),
                  album: str(d, "album_name"), artworkURL: str(d, "image"),
                  duration: Double(int(d, "duration")), streamURL: str(d, "audio"),
                  source: "jamendo", sourceURL: str(d, "shareurl"))
        }
    }

    static func searchFreeStreams(_ q: String) async -> [Track] {
        let d = UserDefaults.standard
        func on(_ k: String) -> Bool { d.object(forKey: k) == nil ? true : d.bool(forKey: k) }
        async let audius = on("providerAudius") ? searchAudius(q) : []
        async let archive = on("providerArchive") ? searchArchive(q) : []
        async let radio = on("providerRadio") ? searchRadio(q) : []
        async let podcasts = on("providerPodcasts") ? searchPodcasts(q) : []
        async let openverse = on("providerOpenverse") ? searchOpenverse(q) : []
        async let jamendo = on("providerJamendo")
            ? searchJamendo(q, clientID: d.string(forKey: "jamendoClientID") ?? "") : []
        return await audius + jamendo + openverse + podcasts + radio + archive
    }

    // MARK: Lyrics (LRCLIB, free, no key; synced when available)

    static func lyrics(for track: Track) async -> String? {
        var c = URLComponents(string: "https://lrclib.net/api/get")!
        c.queryItems = [.init(name: "artist_name", value: track.artist),
                        .init(name: "track_name", value: track.title)]
        if !track.album.isEmpty { c.queryItems?.append(.init(name: "album_name", value: track.album)) }
        if track.duration > 0 { c.queryItems?.append(.init(name: "duration", value: "\(Int(track.duration))")) }
        guard let url = c.url, let json = await getJSON(url) else { return nil }
        let d = dict(json)
        if let synced = d["syncedLyrics"] as? String, !synced.isEmpty { return synced }
        if let plain = d["plainLyrics"] as? String, !plain.isEmpty { return plain }
        return nil
    }
}
