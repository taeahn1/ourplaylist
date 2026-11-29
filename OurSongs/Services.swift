import Foundation
import MusicKit

/// Search via the public iTunes Search API (no key needed). Returns Apple Music catalog IDs.
enum SearchService {
    private struct Response: Decodable { let results: [Item] }
    private struct Item: Decodable {
        let trackId: Int
        let trackName: String
        let artistName: String
        let artworkUrl100: String?
    }

    static func search(_ term: String) async throws -> [Song] {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [
            .init(name: "term", value: term),
            .init(name: "media", value: "music"),
            .init(name: "entity", value: "song"),
            .init(name: "country", value: "US"),
            .init(name: "limit", value: "30"),
        ]
        let (data, _) = try await URLSession.shared.data(from: c.url!)
        let r = try JSONDecoder().decode(Response.self, from: data)
        return r.results.map { item in
            Song(title: item.trackName,
                 artist: item.artistName,
                 artworkURL: item.artworkUrl100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100", with: "600x600")) },
                 appleMusicID: String(item.trackId),
                 addedBy: "")
        }
    }
}

/// Pushes the shared list into a library playlist on the Apple Music user's phone.
enum AppleMusicSync {
    static let playlistName = "우리 노래"

    enum SyncError: LocalizedError {
        case notAuthorized
        var errorDescription: String? { "설정에서 애플뮤직 접근을 허용해 주세요" }
    }

    @MainActor
    static func sync(_ songs: [Song]) async throws -> Int {
        guard await MusicAuthorization.request() == .authorized else { throw SyncError.notAuthorized }

        var req = MusicLibraryRequest<Playlist>()
        req.filter(text: playlistName)
        let playlist: Playlist
        if let existing = try await req.response().items.first(where: { $0.name == playlistName }) {
            playlist = existing
        } else {
            playlist = try await MusicLibrary.shared.createPlaylist(name: playlistName, description: "둘이 함께 만드는 플레이리스트")
        }

        let detailed = try await playlist.with([.tracks])
        let haveTitles = Set((detailed.tracks ?? []).map { "\($0.title)|\($0.artistName)" })

        var added = 0
        for s in songs.reversed() {
            guard let id = s.appleMusicID, !haveTitles.contains("\(s.title)|\(s.artist)") else { continue }
            let r = MusicCatalogResourceRequest<MusicKit.Song>(matching: \.id, equalTo: MusicItemID(id))
            if let item = try await r.response().items.first {
                _ = try await MusicLibrary.shared.add(item, to: playlist)
                added += 1
            }
        }
        return added
    }
}
