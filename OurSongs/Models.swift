import SwiftUI
import CloudKit

// MARK: - Music apps

enum MusicApp: String, CaseIterable, Identifiable, Codable {
    case apple, youtube, spotify
    var id: String { rawValue }

    var name: String {
        switch self {
        case .apple: "Apple Music"
        case .youtube: "YouTube Music"
        case .spotify: "Spotify"
        }
    }
    var symbol: String {
        switch self {
        case .apple: "applelogo"
        case .youtube: "play.fill"
        case .spotify: "waveform"
        }
    }
    var tint: Color {
        switch self {
        case .apple: Color(hex: 0xFA2D48)
        case .youtube: Color(hex: 0xFF0033)
        case .spotify: Color(hex: 0x1DB954)
        }
    }
}

// MARK: - Space (a couple, a team, or just me) → many playlists

struct Space: Identifiable, Hashable {
    var id: String               // zone name
    var name: String
    var emoji: String
    var isOwner: Bool
    var memberCount: Int = 1
    var createdAt: Date = .now
    var zoneID: CKRecordZone.ID?

    static func == (a: Space, b: Space) -> Bool {
        a.id == b.id && a.name == b.name && a.emoji == b.emoji && a.memberCount == b.memberCount
    }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct Playlist: Identifiable, Hashable {
    var id: String = UUID().uuidString
    var spaceID: String
    var name: String
    var emoji: String
    var createdAt: Date = .now
}

struct Song: Identifiable, Hashable {
    var id: String = UUID().uuidString
    var playlistID: String = ""
    var title: String
    var artist: String
    var artworkURL: URL?
    var appleMusicID: String?
    var isrc: String?
    var youtubeVideoID: String?
    var addedBy: String = ""
    var note: String = ""
    var addedAt: Date = .now
    var hearts: Int = 0

    private var query: String {
        "\(title) \(artist)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
    }

    func url(for app: MusicApp) -> URL {
        switch app {
        case .apple:
            if let id = appleMusicID, let u = URL(string: "https://music.apple.com/song/\(id)") { return u }
            return URL(string: "https://music.apple.com/search?term=\(query)")!
        case .youtube:
            if let v = youtubeVideoID, let u = URL(string: "https://music.youtube.com/watch?v=\(v)") { return u }
            return URL(string: "https://music.youtube.com/search?q=\(query)")!
        case .spotify:
            return URL(string: "https://open.spotify.com/search/\(query)")!
        }
    }
}

// MARK: - Demo data (simulator / UI tests)

enum Demo {
    static let art = [
        "https://is1-ssl.mzstatic.com/image/thumb/Music126/v4/0d/0f/2e/0d0f2e43-0b3a-3e45-4bd0-1d8e5d3d1c0f/cover.jpg/600x600bb.jpg",
    ]
    static let spaces: [Space] = [
        Space(id: "s1", name: "Us", emoji: "💕", isOwner: true, memberCount: 2),
        Space(id: "s2", name: "Class of ’19", emoji: "🎓", isOwner: false, memberCount: 5),
    ]
    static let playlists: [Playlist] = [
        Playlist(id: "p1", spaceID: "s1", name: "Late night drive", emoji: "🚗"),
        Playlist(id: "p2", spaceID: "s1", name: "Rainy Sunday", emoji: "🌧"),
        Playlist(id: "p3", spaceID: "s1", name: "Wedding maybe?", emoji: "💍"),
        Playlist(id: "p4", spaceID: "s2", name: "Road trip", emoji: "🏕"),
    ]
    static let songs: [Song] = [
        Song(playlistID: "p1", title: "Love wins all", artist: "IU", addedBy: "🐰", note: "The first song we heard together", hearts: 2),
        Song(playlistID: "p1", title: "Bam Yang Gang", artist: "BIBI", addedBy: "🐻", note: "for the drive home"),
        Song(playlistID: "p1", title: "Supernova", artist: "aespa", addedBy: "🐰", hearts: 1),
        Song(playlistID: "p1", title: "Ditto", artist: "NewJeans", addedBy: "🐻"),
        Song(playlistID: "p2", title: "Blueming", artist: "IU", addedBy: "🐻"),
        Song(playlistID: "p4", title: "Hype Boy", artist: "NewJeans", addedBy: "🦊"),
    ]
}
