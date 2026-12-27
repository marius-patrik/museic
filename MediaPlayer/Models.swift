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
}

struct Playlist: Identifiable, Codable {
    var id: String = UUID().uuidString
    var name: String
    var trackIDs: [String] = []
}
