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

/// Mirrors a Sharelist playlist into the user's Apple Music library.
/// Robust to storefront differences (US IDs missing in KR etc.): per-song lookup → search fallback,
/// one failure never stops the rest, remembers what it already added.
enum AppleMusicSync {
    struct Result { var added: Int; var missing: Int }
    struct SyncFailure: LocalizedError { let message: String; var errorDescription: String? { message } }
    @MainActor static var lastError: String?

    enum SyncError: LocalizedError {
        case notAuthorized, noSubscription
        var errorDescription: String? {
            switch self {
            case .notAuthorized: String(localized: "Allow Apple Music access in Settings")
            case .noSubscription: String(localized: "An Apple Music subscription is needed to save playlists")
            }
        }
    }

    @MainActor
    static func sync(_ songs: [Song], name: String, key: String? = nil) async throws -> Int {
        try await syncDetailed(songs, name: name, key: key ?? name).added
    }

    @MainActor
    static func syncDetailed(_ songs: [Song], name: String, key: String) async throws -> Result {
        guard await MusicAuthorization.request() == .authorized else { throw SyncError.notAuthorized }
        if let sub = try? await MusicSubscription.current, !sub.canPlayCatalogContent { throw SyncError.noSubscription }

        let title = "\(name) · Sharelist"
        let defaults = UserDefaults.standard
        let idKey = "am-playlist-\(key)", doneKey = "am-added-\(key)"
        var done = Set(defaults.stringArray(forKey: doneKey) ?? [])

        // Find our playlist: remembered id first, then by name; create if missing.
        var playlist: MusicKit.Playlist?
        if let saved = defaults.string(forKey: idKey) {
            var req = MusicLibraryRequest<MusicKit.Playlist>()
            req.filter(matching: \.id, equalTo: MusicItemID(saved))
            playlist = try? await req.response().items.first
        }
        if playlist == nil {
            var req = MusicLibraryRequest<MusicKit.Playlist>()
            req.filter(text: title)
            playlist = try? await req.response().items.first { $0.name == title }
        }
        if playlist == nil {
            playlist = try await MusicLibrary.shared.createPlaylist(name: title, description: "Made together on Sharelist")
            done = []
        }
        guard let playlist else { return Result(added: 0, missing: songs.count) }
        defaults.set(playlist.id.rawValue, forKey: idKey)

        // Resolve every song in the user's storefront (works for playback too).
        var items: [MusicKit.Song] = []
        var missing = 0
        for s in songs {
            if let item = await resolve(s) { items.append(item) } else { missing += 1 }
        }
        guard !items.isEmpty else { return Result(added: 0, missing: missing) }

        // 1) Replace the playlist's contents in one go (keeps Sharelist order, no duplicates).
        do {
            _ = try await MusicLibrary.shared.edit(playlist, items: items)
            defaults.set(songs.map(\.id), forKey: doneKey)
            return Result(added: items.count, missing: missing)
        } catch {
            lastError = error.localizedDescription
        }
        // 2) Fallback: add one by one (library first, then playlist).
        var added = 0
        for (i, item) in items.enumerated() where !done.contains(songs[min(i, songs.count - 1)].id) {
            do {
                try? await MusicLibrary.shared.add(item)
                _ = try await MusicLibrary.shared.add(item, to: playlist)
                added += 1
            } catch { lastError = error.localizedDescription }
        }
        if added == 0, let e = lastError { throw SyncFailure(message: e) }
        return Result(added: added, missing: missing)
    }

    /// Catalog song for this Sharelist song in the user's own storefront.
    static func resolve(_ s: Song) async -> MusicKit.Song? {
        if let id = s.appleMusicID {
            let r = MusicCatalogResourceRequest<MusicKit.Song>(matching: \.id, equalTo: MusicItemID(id))
            if let hit = try? await r.response().items.first { return hit }
        }
        var q = MusicCatalogSearchRequest(term: "\(s.title) \(s.artist)", types: [MusicKit.Song.self])
        q.limit = 5
        guard let hits = try? await q.response().songs else { return nil }
        let t = s.title.lowercased()
        return hits.first { $0.title.lowercased() == t } ?? hits.first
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
            if url.path.contains("/playlist/") { return await applePlaylist(id: url.lastPathComponent, url: url) }
            let id = q("i") ?? (url.path.contains("/song/") ? url.lastPathComponent : nil)
            if let id, let s = await lookup(id: id) { return .song(s) }
            return .failed(String(localized: "Couldn’t find that song"))
        }
        if host.contains("youtube.com") || host == "youtu.be" {
            let vid = host == "youtu.be" ? url.lastPathComponent : q("v")
            if let list = q("list"), vid == nil || url.path.contains("playlist"), !list.hasPrefix("RD") {
                return await youtubePlaylist(list)
            }
            guard let vid, !vid.isEmpty else {
                return .failed(String(localized: "Couldn’t read that link"))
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

    // MARK: YouTube / YouTube Music playlists (public or unlisted)

    private static let desktopUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"

    private static func youtubePlaylist(_ list: String) async -> Outcome {
        guard let u = URL(string: "https://www.youtube.com/playlist?list=\(list)") else { return .failed(String(localized: "Couldn’t read that link")) }
        var req = URLRequest(url: u)
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        guard let (d, _) = try? await URLSession.shared.data(for: req), let html = String(data: d, encoding: .utf8) else {
            return .failed(String(localized: "Couldn’t read that link"))
        }
        let name = firstMatch(#""playlistMetadataRenderer":\{"title":"([^"]+)""#, in: html) ?? "YouTube playlist"
        var ids: [String] = []
        for m in allMatches(#""videoId":"([A-Za-z0-9_-]{11})""#, in: html) where !ids.contains(m) { ids.append(m) }
        ids = Array(ids.prefix(100))
        guard !ids.isEmpty else { return .failed(String(localized: "This playlist is private or empty")) }
        var found = [Int: Song]()
        await withTaskGroup(of: (Int, Song?).self) { g in
            var next = 0
            func add() { let i = next; next += 1; g.addTask { (i, await song(fromVideo: ids[i])) } }
            for _ in 0..<min(8, ids.count) { add() }
            while let (i, s) = await g.next() {
                if let s { found[i] = s }
                if next < ids.count { add() }
            }
        }
        let songs = (0..<ids.count).compactMap { found[$0] }
        return songs.isEmpty ? .failed(String(localized: "Couldn’t read that link")) : .playlist(name: name.htmlDecoded, songs: songs)
    }

    private static func song(fromVideo vid: String) async -> Song? {
        guard let meta = await oembed("https://www.youtube.com/oembed?format=json&url=https://www.youtube.com/watch?v=\(vid)") else { return nil }
        let artist = (meta.author ?? "").replacingOccurrences(of: " - Topic", with: "")
        var s = await bestMatch(title: clean(meta.title), artist: artist) ?? Song(title: clean(meta.title), artist: artist)
        s.youtubeVideoID = vid
        return s
    }

    private static func firstMatch(_ pattern: String, in s: String) -> String? { allMatches(pattern, in: s).first }
    private static func allMatches(_ pattern: String, in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap {
            Range($0.range(at: 1), in: s).map { String(s[$0]) }
        }
    }

    // MARK: Apple Music playlists

    @MainActor
    private static func applePlaylist(id: String, url: URL) async -> Outcome {
        let official = await applePlaylistOfficial(id: id)
        if case .playlist = official { return official }
        // User-shared playlists (pl.u-…) often aren't readable via the catalog API → read the public page.
        return await applePlaylistFromWeb(url) ?? official
    }

    private static func applePlaylistFromWeb(_ url: URL) async -> Outcome? {
        var req = URLRequest(url: url)
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        guard let (d, _) = try? await URLSession.shared.data(for: req), let html = String(data: d, encoding: .utf8),
              let json = firstMatch(#"<script[^>]*application/ld\+json[^>]*>(.*?)</script>"#, in: html.replacingOccurrences(of: "\n", with: " ")),
              let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let tracks = obj["track"] as? [[String: Any]], !tracks.isEmpty else { return nil }
        let name = obj["name"] as? String ?? "Apple Music"
        let ids = tracks.compactMap { ($0["url"] as? String).flatMap { URL(string: $0)?.lastPathComponent } }
        var byID = [String: Song]()
        for chunk in stride(from: 0, to: ids.count, by: 150).map({ Array(ids[$0..<min($0 + 150, ids.count)]) }) {
            for s in await lookup(ids: chunk) { if let a = s.appleMusicID { byID[a] = s } }
        }
        let songs: [Song] = tracks.enumerated().map { i, t in
            let id = i < ids.count ? ids[i] : nil
            if let id, let s = byID[id] { return s }
            return Song(title: t["name"] as? String ?? "", artist: "", appleMusicID: id)
        }.filter { !$0.title.isEmpty }
        return songs.isEmpty ? nil : .playlist(name: name, songs: songs)
    }

    private static func lookup(ids: [String]) async -> [Song] {
        guard !ids.isEmpty, let u = URL(string: "https://itunes.apple.com/lookup?id=\(ids.joined(separator: ","))&entity=song"),
              let (d, _) = try? await URLSession.shared.data(from: u),
              let r = try? JSONDecoder().decode(Lookup.self, from: d) else { return [] }
        return r.results.compactMap { x in
            guard let tid = x.trackId else { return nil }
            return Song(title: x.trackName ?? "", artist: x.artistName ?? "",
                        artworkURL: x.artworkUrl100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100", with: "600x600")) },
                        appleMusicID: String(tid))
        }
    }

    @MainActor
    private static func applePlaylistOfficial(id: String) async -> Outcome {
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
    private static let ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"
    private static let bad = ["lyric", "live", "cover", "reaction", "karaoke", "m/v", " mv", "가사", "해석", "커버", "라이브",
                              "instrumental", "sped up", "slowed", "remix", "1 hour", "8d", "fancam", "직캠"]

    /// Prefer the official audio track (Topic channel / "Official Audio" / artist channel) over MVs, lyrics, covers.
    static func videoID(title: String, artist: String) async -> String? {
        let q = "\(artist) \(title) official audio".trimmingCharacters(in: .whitespaces)
        var c = URLComponents(string: "https://www.youtube.com/results")!
        c.queryItems = [.init(name: "search_query", value: q)]
        var req = URLRequest(url: c.url!)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        guard let (d, _) = try? await URLSession.shared.data(for: req),
              let html = String(data: d, encoding: .utf8) else { return nil }

        let candidates = parse(html)
        guard !candidates.isEmpty else {
            // Page format changed → old behaviour: first video on the page.
            guard let r = html.range(of: #""videoId":"([A-Za-z0-9_-]{11})""#, options: .regularExpression) else { return nil }
            return String(String(html[r]).dropFirst(11).prefix(11))
        }
        let best = candidates.prefix(10).enumerated().max { a, b in
            score(a.element, artist: artist, title: title, rank: a.offset) < score(b.element, artist: artist, title: title, rank: b.offset)
        }
        return best?.element.id
    }

    struct Candidate { let id: String; let title: String; let channel: String }

    private static func score(_ c: Candidate, artist: String, title: String, rank: Int) -> Double {
        let t = c.title.lowercased(), ch = c.channel.lowercased(), want = title.lowercased()
        var s = -Double(rank) * 0.5
        if ch.hasSuffix(" - topic") { s += 10 }
        if t.contains("official audio") || t.contains("(audio)") || t.contains("[audio]") { s += 6 }
        let a = artist.lowercased().replacingOccurrences(of: " ", with: "")
        if !a.isEmpty, ch.replacingOccurrences(of: " ", with: "").contains(a) || ch.contains("vevo") { s += 4 }
        if t.contains(want) { s += 2 }
        for b in bad where t.contains(b) && !want.contains(b) { s -= 6 }
        if t.contains("official music video") || t.contains("official video") { s -= 2 }
        return s
    }

    private static func parse(_ html: String) -> [Candidate] {
        guard let r = html.range(of: #"var ytInitialData = (\{.*?\});</script>"#, options: .regularExpression) else { return [] }
        let raw = String(html[r]).dropFirst("var ytInitialData = ".count).dropLast(";</script>".count)
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) else { return [] }
        var out: [Candidate] = []
        func text(_ any: Any?) -> String {
            ((any as? [String: Any])?["runs"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined() ?? ""
        }
        func walk(_ o: Any) {
            if let d = o as? [String: Any] {
                if let v = d["videoRenderer"] as? [String: Any], let id = v["videoId"] as? String {
                    out.append(Candidate(id: id, title: text(v["title"]), channel: text(v["ownerText"])))
                }
                for x in d.values { walk(x) }
            } else if let a = o as? [Any] { for x in a { walk(x) } }
        }
        walk(obj)
        return out
    }
}

// MARK: - YouTube Music queue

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
}

extension String {
    /// Minimal HTML entity decoding for titles scraped from pages.
    var htmlDecoded: String {
        var s = self
        for (k, v) in ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&lt;": "<", "&gt;": ">", "\\u0026": "&"] { s = s.replacingOccurrences(of: k, with: v) }
        return s
    }
}
