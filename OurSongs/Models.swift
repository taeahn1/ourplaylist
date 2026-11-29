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
    var color: String = "coral"
    var createdAt: Date = .now
    var zoneID: CKRecordZone.ID?

    static func == (a: Space, b: Space) -> Bool {
        a.id == b.id && a.name == b.name && a.emoji == b.emoji && a.memberCount == b.memberCount && a.color == b.color
    }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct Playlist: Identifiable, Hashable {
    var id: String = UUID().uuidString
    var spaceID: String
    var name: String
    var emoji: String
    var createdAt: Date = .now
    var color: String = "coral"
    var coverURL: URL? = nil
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
    var addedByID: String = ""
    var note: String = ""
    var addedAt: Date = .now
    var hearts: Int = 0
    var position: Double = 0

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

// MARK: - Demo data (simulator / UI tests / store screenshots). Original songs & art.

enum Demo {
    static func art(_ n: Int) -> URL { URL(string: "https://taeahn1.github.io/ourplaylist/demo/c\(n).jpg")! }
    static let spaces: [Space] = [
        Space(id: "s1", name: String(localized: "Us"), emoji: "💕", isOwner: true, memberCount: 2),
        Space(id: "s2", name: String(localized: "Roommates"), emoji: "🏠", isOwner: false, memberCount: 4),
    ]
    static let playlists: [Playlist] = [
        Playlist(id: "p1", spaceID: "s1", name: String(localized: "Late night drive"), emoji: "🚗", createdAt: .now),
        Playlist(id: "p2", spaceID: "s1", name: String(localized: "Rainy Sunday"), emoji: "🌧", createdAt: .now.addingTimeInterval(-60)),
        Playlist(id: "p3", spaceID: "s1", name: String(localized: "Wedding maybe?"), emoji: "💍", createdAt: .now.addingTimeInterval(-120)),
        Playlist(id: "p5", spaceID: "s1", name: String(localized: "Summer ’26"), emoji: "🏖", createdAt: .now.addingTimeInterval(-180)),
        Playlist(id: "p4", spaceID: "s2", name: String(localized: "Friday dinner"), emoji: "🍝"),
    ]
    static let likes: [Like] = []
    static let songs: [Song] = [
        Song(playlistID: "p1", title: "Last Train Home", artist: "Juno & the Lights", artworkURL: art(1), addedBy: "🐰", addedByID: "me", note: String(localized: "the night we missed the last train"), addedAt: .now, hearts: 2),
        Song(playlistID: "p1", title: "Shooting Stars Over Town", artist: "Mira Sol", artworkURL: art(3), addedBy: "🐻", addedByID: "partner", note: String(localized: "windows down"), addedAt: .now.addingTimeInterval(-50)),
        Song(playlistID: "p1", title: "Record Player", artist: "Hazel Room", artworkURL: art(8), addedBy: "🐰", addedByID: "me", addedAt: .now.addingTimeInterval(-90), hearts: 1),
        Song(playlistID: "p1", title: "Lighthouse", artist: "Odie Park", artworkURL: art(9), addedBy: "🐻", addedByID: "partner", note: String(localized: "you’re mine 🕯"), addedAt: .now.addingTimeInterval(-130)),
        Song(playlistID: "p1", title: "Seaside Bicycle", artist: "Coast Club", artworkURL: art(4), addedBy: "🐰", addedByID: "me", addedAt: .now.addingTimeInterval(-170)),
        Song(playlistID: "p2", title: "Two Cats, One Window", artist: "Little Bloom", artworkURL: art(2), addedBy: "🐻", addedByID: "partner", note: String(localized: "us on sundays"), hearts: 3),
        Song(playlistID: "p2", title: "Umbrella for Two", artist: "Ivy Hart", artworkURL: art(6), addedBy: "🐰", addedByID: "me", addedAt: .now.addingTimeInterval(-60)),
        Song(playlistID: "p3", title: "Ranunculus", artist: "Fern & Odie", artworkURL: art(5), addedBy: "🐰", addedByID: "me", note: String(localized: "walk down the aisle?"), hearts: 5),
        Song(playlistID: "p5", title: "Lemon Picnic", artist: "Sunny Days", artworkURL: art(7), addedBy: "🐻", addedByID: "partner"),
        Song(playlistID: "p4", title: "Lemon Picnic", artist: "Sunny Days", artworkURL: art(7), addedBy: "🦊", addedByID: "partner"),
        Song(playlistID: "p4", title: "Record Player", artist: "Hazel Room", artworkURL: art(8), addedBy: "🐼", addedByID: "partner"),
    ]
}
