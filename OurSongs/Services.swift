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

    enum SyncError: LocalizedError {
        case notAuthorized
        var errorDescription: String? { String(localized: "Allow Apple Music access in Settings") }
    }

    @MainActor
    static func sync(_ songs: [Song], name: String) async throws -> Int {
        let playlistName = "\(name) · Sharelist"
        guard await MusicAuthorization.request() == .authorized else { throw SyncError.notAuthorized }

        var req = MusicLibraryRequest<MusicKit.Playlist>()
        req.filter(text: playlistName)
        let playlist: MusicKit.Playlist
        if let existing = try await req.response().items.first(where: { $0.name == playlistName }) {
            playlist = existing
        } else {
            playlist = try await MusicLibrary.shared.createPlaylist(name: playlistName, description: "Made together on Sharelist")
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

/// YouTube's anonymous queue link: opens every song as one playlist the user can save. Max 50.
enum YouTubeExport {
    /// Whole list as a YouTube *Music* queue: make a temporary YouTube list (TLGG…),
    /// then open it on music.youtube.com so the YouTube Music app plays it.
    static func musicQueueURL(_ songs: [Song]) async -> URL {
        let ids = Array(songs.compactMap(\.youtubeVideoID).prefix(50))
        guard let first = ids.first else { return songs.first?.url(for: .youtube) ?? URL(string: "https://music.youtube.com")! }
        if ids.count > 1, let u = URL(string: "https://www.youtube.com/watch_videos?video_ids=" + ids.joined(separator: ",")) {
            var req = URLRequest(url: u)
            req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
            req.httpMethod = "HEAD"
            if let (_, resp) = try? await URLSession.shared.data(for: req),
               let final = resp.url, let list = URLComponents(url: final, resolvingAgainstBaseURL: false)?
                   .queryItems?.first(where: { $0.name == "list" })?.value,
               let m = URL(string: "https://music.youtube.com/watch?v=\(first)&list=\(list)") {
                return m
            }
        }
        return URL(string: "https://music.youtube.com/watch?v=\(first)")!
    }

    static func queueURL(_ songs: [Song]) -> URL {
        let ids = songs.compactMap(\.youtubeVideoID).prefix(50)
        if ids.count == 1, let u = URL(string: "https://music.youtube.com/watch?v=\(ids[ids.startIndex])") { return u }
        if !ids.isEmpty, let u = URL(string: "https://www.youtube.com/watch_videos?video_ids=" + ids.joined(separator: ",")) { return u }
        return songs.first?.url(for: .youtube) ?? URL(string: "https://music.youtube.com")!
    }
}

// MARK: - Links → songs (paste or share a link from any music app)

enum LinkImport {
    enum Outcome {
        case song(Song)
        case playlist(name: String, songs: [Song])
        case failed(String)
    }

    static func firstURL(in text: String) -> URL? {
        let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        return d?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.url
    }

    static func isMusicLink(_ url: URL) -> Bool {
        let h = url.host?.lowercased() ?? ""
        return h.contains("music.apple.com") || h.contains("youtube.com") || h == "youtu.be" || h.contains("spotify.com")
    }

    static func resolve(_ text: String) async -> Outcome {
        guard let url = firstURL(in: text), isMusicLink(url) else {
            return .failed(String(localized: "That doesn’t look like a music link"))
        }
        let host = url.host?.lowercased() ?? ""
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        func q(_ k: String) -> String? { comps?.queryItems?.first { $0.name == k }?.value }

        if host.contains("music.apple.com") {
            if url.path.contains("/playlist/") { return await applePlaylist(id: url.lastPathComponent) }
            let id = q("i") ?? (url.path.contains("/song/") ? url.lastPathComponent : nil)
            if let id, let s = await lookup(id: id) { return .song(s) }
            return .failed(String(localized: "Couldn’t find that song"))
        }
        if host.contains("youtube.com") || host == "youtu.be" {
            let vid = host == "youtu.be" ? url.lastPathComponent : q("v")
            guard let vid, !vid.isEmpty else {
                return .failed(String(localized: "YouTube playlists aren’t supported yet — share a single song"))
            }
            guard let meta = await oembed("https://www.youtube.com/oembed?format=json&url=https://www.youtube.com/watch?v=\(vid)") else {
                return .failed(String(localized: "Couldn’t read that link"))
            }
            let artist = (meta.author ?? "").replacingOccurrences(of: " - Topic", with: "")
            var s = await bestMatch(title: clean(meta.title), artist: artist) ?? Song(title: clean(meta.title), artist: artist)
            s.youtubeVideoID = vid
            return .song(s)
        }
        if host.contains("spotify.com") {
            guard url.path.contains("/track/") else {
                return .failed(String(localized: "Spotify playlists can’t be read — share a single song"))
            }
            guard let meta = await oembed("https://open.spotify.com/oembed?url=\(url.absoluteString)") else {
                return .failed(String(localized: "Couldn’t read that link"))
            }
            if let s = await bestMatch(title: clean(meta.title), artist: "") { return .song(s) }
            return .song(Song(title: meta.title, artist: ""))
        }
        return .failed(String(localized: "Couldn’t read that link"))
    }

    // MARK: helpers

    private struct OEmbed: Decodable { let title: String; let author_name: String?; var author: String? { author_name } }

    private static func oembed(_ s: String) async -> OEmbed? {
        guard let u = URL(string: s.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? s),
              let (d, _) = try? await URLSession.shared.data(from: u) else { return nil }
        return try? JSONDecoder().decode(OEmbed.self, from: d)
    }

    /// "IU - Love wins all (Official MV)" → "IU Love wins all"
    static func clean(_ t: String) -> String {
        var s = t
        for pat in [#"\([^)]*\)"#, #"\[[^\]]*\]"#, #"(?i)official.*$"#, #"(?i)\bM/?V\b"#, #"(?i)lyrics?"#] {
            s = s.replacingOccurrences(of: pat, with: "", options: .regularExpression)
        }
        return s.replacingOccurrences(of: " - ", with: " ").replacingOccurrences(of: "|", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func bestMatch(title: String, artist: String) async -> Song? {
        let term = artist.isEmpty || title.lowercased().contains(artist.lowercased()) ? title : "\(title) \(artist)"
        return (try? await SearchService.search(term))?.first
    }

    private struct Lookup: Decodable {
        let results: [R]
        struct R: Decodable { let trackId: Int?; let trackName: String?; let artistName: String?; let artworkUrl100: String? }
    }

    private static func lookup(id: String) async -> Song? {
        guard let u = URL(string: "https://itunes.apple.com/lookup?id=\(id)&entity=song"),
              let (d, _) = try? await URLSession.shared.data(from: u),
              let r = try? JSONDecoder().decode(Lookup.self, from: d).results.first(where: { $0.trackId != nil }),
              let tid = r.trackId else { return nil }
        return Song(title: r.trackName ?? "", artist: r.artistName ?? "",
                    artworkURL: r.artworkUrl100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100", with: "600x600")) },
                    appleMusicID: String(tid))
    }

    @MainActor
    private static func applePlaylist(id: String) async -> Outcome {
        if MusicAuthorization.currentStatus == .notDetermined { _ = await MusicAuthorization.request() }
        do {
            let req = MusicCatalogResourceRequest<MusicKit.Playlist>(matching: \.id, equalTo: MusicItemID(id))
            guard let pl = try await req.response().items.first else { return .failed(String(localized: "Couldn’t find that playlist")) }
            let full = try await pl.with([.tracks])
            let list: [Song] = (full.tracks ?? []).map { t in
                Song(title: t.title, artist: t.artistName,
                     artworkURL: t.artwork?.url(width: 600, height: 600),
                     appleMusicID: t.id.rawValue)
            }
            return .playlist(name: pl.name, songs: list)
        } catch {
            return .failed(String(localized: "Allow Apple Music access to import playlists"))
        }
    }
}

// MARK: - YouTube video IDs (no API key): first result of YouTube search, cached on the song.

enum YouTubeLookup {
    static func videoID(title: String, artist: String) async -> String? {
        let q = "\(artist) \(title)".trimmingCharacters(in: .whitespaces)
        var c = URLComponents(string: "https://www.youtube.com/results")!
        c.queryItems = [.init(name: "search_query", value: q)]
        var req = URLRequest(url: c.url!)
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        guard let (d, _) = try? await URLSession.shared.data(for: req),
              let html = String(data: d, encoding: .utf8),
              let r = html.range(of: #""videoId":"([A-Za-z0-9_-]{11})""#, options: .regularExpression) else { return nil }
        let m = String(html[r])
        return String(m.dropFirst(11).prefix(11))
    }
}
