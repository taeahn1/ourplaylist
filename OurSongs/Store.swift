import Foundation
import CloudKit
import Observation
import MusicKit

/// Data layer. Each Space is its own CloudKit record zone; sharing a Space shares the whole zone
/// (all its playlists and songs) via one invite link. Owners read/write the private DB,
/// members read/write the shared DB. `-demo` launch arg uses in-memory data.
@MainActor
@Observable
final class Store {
    static let shared = Store()

    var spaces: [Space] = []
    var playlists: [Playlist] = []
    var songs: [Song] = []
    var isLoading = false
    var banner: String?
    var likes: [Like] = []
    var myID: String = ""
    var announceReady = false
    var iCloudAvailable = true
    var openPlaylistID: String?
    var celebration: Int?   // 10 / 50 / 100 songs milestone
    static let maxMembers = 8

    var onboarded: Bool { didSet { defaults.set(onboarded, forKey: "onboarded") } }
    var myEmoji: String { didSet { defaults.set(myEmoji, forKey: "myEmoji"); profileChanged() } }
    var myName: String { didSet { defaults.set(myName, forKey: "myName"); profileChanged() } }
    /// userID → latest nickname + character (from per-group Member records).
    var people: [String: Person] = [:]
    var myApp: MusicApp { didSet { defaults.set(myApp.rawValue, forKey: "myApp") } }
    var lastPlaylistID: String? { didSet { defaults.set(lastPlaylistID, forKey: "lastPlaylist") } }

    let demo: Bool
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored lazy var container = CKContainer(identifier: "iCloud.io.github.taeahn1.sharelist.data")
    @ObservationIgnored var privateDB: CKDatabase { container.privateCloudDatabase }
    @ObservationIgnored var sharedDB: CKDatabase { container.sharedCloudDatabase }

    private init() {
        let args = ProcessInfo.processInfo.arguments
        demo = args.contains("-demo")
        if args.contains("-reset") {
            for k in ["onboarded", "myEmoji", "myName", "myApp", "lastPlaylist"] { UserDefaults.standard.removeObject(forKey: k) }
        }
        onboarded = defaults.bool(forKey: "onboarded")
        myEmoji = defaults.string(forKey: "myEmoji") ?? "🐰"
        myName = defaults.string(forKey: "myName") ?? ""
        myApp = MusicApp(rawValue: defaults.string(forKey: "myApp") ?? "") ?? .apple
        lastPlaylistID = defaults.string(forKey: "lastPlaylist")
        if demo {
            myID = "me"
            myName = myName.isEmpty ? "Alex" : myName
            people = ["partner": Person(id: "partner", name: "Sam", emoji: "🐻", spaces: ["s1"]),
                      "me": Person(id: "me", name: "Alex", emoji: "🐰", spaces: ["s1", "s2"])]
            spaces = Demo.spaces; playlists = Demo.playlists; songs = Demo.songs
            likes = songs.filter { $0.hearts > 0 }.map {
                let mine = $0.addedByID == "me"
                return Like(id: "like-\($0.id)-x", songID: $0.id, playlistID: $0.playlistID,
                            user: mine ? "partner" : "me", emoji: mine ? "🐻" : "🐰")
            }
            if args.contains("-onboarded") { onboarded = true }
        }
    }

    // MARK: Queries

    func playlists(in space: Space) -> [Playlist] {
        playlists.filter { $0.spaceID == space.id }.sorted { $0.createdAt > $1.createdAt }
    }
    func songs(in playlist: Playlist) -> [Song] {
        songs.filter { $0.playlistID == playlist.id }.sorted {
            $0.position != $1.position ? $0.position < $1.position : $0.addedAt > $1.addedAt
        }
    }
    func space(of playlist: Playlist) -> Space? { spaces.first { $0.id == playlist.spaceID } }
    /// Who is in a group: me first, then everyone with a profile or a song there.
    func people(in space: Space) -> [Person] {
        let ids = Set(playlists(in: space).map(\.id))
        var order: [String] = [myID]
        for p in people.values where p.spaces.contains(space.id) && !order.contains(p.id) { order.append(p.id) }
        for s in songs where ids.contains(s.playlistID) && !s.addedByID.isEmpty && !order.contains(s.addedByID) { order.append(s.addedByID) }
        return order.prefix(8).map { uid in person(uid, fallbackEmoji: songs.first { $0.addedByID == uid }?.addedBy ?? "💕") }
    }
    func members(of space: Space) -> [String] { people(in: space).map(\.emoji) }

    /// Display identity for a user id (latest nickname + character).
    func person(_ id: String, fallbackEmoji: String = "💕") -> Person {
        if id == myID || id.isEmpty && false { return Person(id: id, name: myName, emoji: myEmoji) }
        if let p = people[id] { return p }
        return Person(id: id, name: "", emoji: fallbackEmoji)
    }
    func author(of s: Song) -> Person { s.addedByID.isEmpty ? Person(id: "", name: "", emoji: s.addedBy) : person(s.addedByID, fallbackEmoji: s.addedBy) }
    func covers(for playlist: Playlist) -> [URL] {
        Array(songs(in: playlist).compactMap(\.artworkURL).prefix(4))
    }

    // MARK: Load

    @ObservationIgnored private var lastLoad = Date.distantPast
    /// Records created on this phone that the server hasn't confirmed yet (kept across reloads, retried).
    @ObservationIgnored private var pendingIDs: Set<String> = []
    @ObservationIgnored private var lastAMSync = Date.distantPast
    @ObservationIgnored private var amSyncedCounts: [String: Int] = [:]

    /// Reload unless we just did (pull-to-refresh and pushes pass force: true).
    func refreshIfStale() async {
        guard Date().timeIntervalSince(lastLoad) > 20 else { return }
        await load()
    }

    func load() async {
        guard !demo else { return }
        lastLoad = .now
        let status = (try? await container.accountStatus()) ?? .couldNotDetermine
        iCloudAvailable = status == .available || status == .couldNotDetermine
        guard iCloudAvailable else { return }
        isLoading = true
        defer { isLoading = false }
        if myID.isEmpty { await resolveMyID() }
        var newSpaces: [Space] = [], newPlaylists: [Playlist] = [], newSongs: [Song] = [], newLikes: [Like] = []
        var newPeople: [String: Person] = [:]
        var failedZones: Set<String> = []
        for (db, owner) in [(privateDB, true), (sharedDB, false)] {
            guard let zones = try? await db.allRecordZones() else { continue }
            for zone in zones where zone.zoneID.zoneName != CKRecordZone.ID.defaultZoneName {
                // Page through ALL changes (a single call only returns the first batch).
                var records: [CKRecord] = [], token: CKServerChangeToken? = nil, ok = true
                while true {
                    guard let ch = try? await db.recordZoneChanges(inZoneWith: zone.zoneID, since: token) else { ok = false; break }
                    records += ch.modificationResultsByID.values.compactMap { try? $0.get().record }
                    token = ch.changeToken
                    if !ch.moreComing { break }
                }
                if !ok { failedZones.insert(zone.zoneID.zoneName); if records.isEmpty { continue } }
                var space = Space(id: zone.zoneID.zoneName, name: "Shared", emoji: "💕", isOwner: owner, zoneID: zone.zoneID)
                for rec in records {
                    switch rec.recordType {
                    case "Space":
                        space.name = rec["name"] as? String ?? space.name
                        space.emoji = rec["emoji"] as? String ?? space.emoji
                        space.createdAt = rec["createdAt"] as? Date ?? rec.creationDate ?? .now
                        space.color = rec["color"] as? String ?? space.color
                    case "Playlist":
                        newPlaylists.append(Playlist(id: rec.recordID.recordName, spaceID: space.id,
                                                     name: rec["name"] as? String ?? "",
                                                     emoji: rec["emoji"] as? String ?? "🎵",
                                                     createdAt: rec["createdAt"] as? Date ?? .now,
                                                     color: rec["color"] as? String ?? "coral",
                                                     coverURL: Self.persistCover(rec["cover"] as? CKAsset, id: rec.recordID.recordName)))
                    case "Song":
                        if let s = Self.song(from: rec) { newSongs.append(s) }
                    case "Like":
                        if let l = Self.like(from: rec) { newLikes.append(l) }
                    case "Member":
                        if let u = rec["user"] as? String {
                            var p = newPeople[u] ?? Person(id: u, name: rec["name"] as? String ?? "", emoji: rec["emoji"] as? String ?? "💕")
                            p.spaces.insert(space.id)
                            newPeople[u] = p
                        }
                    case CKRecord.SystemType.share:
                        if let share = rec as? CKShare {
                            space.memberCount = max(1, share.participants.filter { $0.acceptanceStatus == .accepted }.count)
                        }
                    default: break
                    }
                }
                newSpaces.append(space)
            }
        }
        // Never drop local data the server didn't return: unconfirmed adds, or zones that failed to load.
        let loadedSpaceIDs = Set(newSpaces.map(\.id))
        for sp in spaces where failedZones.contains(sp.id) && !loadedSpaceIDs.contains(sp.id) { newSpaces.append(sp) }
        let partial = failedZones
        let serverPL = Set(newPlaylists.map(\.id))
        newPlaylists += playlists.filter { !serverPL.contains($0.id) && (partial.contains($0.spaceID) || pendingIDs.contains($0.id)) }
        let serverSongs = Set(newSongs.map(\.id))
        let plSpace = Dictionary(playlists.map { ($0.id, $0.spaceID) }, uniquingKeysWith: { a, _ in a })
        newSongs += songs.filter { !serverSongs.contains($0.id) &&
            (pendingIDs.contains($0.id) || partial.contains(plSpace[$0.playlistID] ?? "")) }
        spaces = newSpaces.sorted { $0.createdAt < $1.createdAt }
        let oldSongs = Set(songs.map(\.id)), oldLikes = Set(likes.map(\.id))
        playlists = newPlaylists
        announce(newSongs: newSongs, newLikes: newLikes, oldSongIDs: oldSongs, oldLikeIDs: oldLikes)
        songs = newSongs
        likes = newLikes
        people = newPeople
        await ensureMyProfile()
        announceReady = true
        writeSnapshot()
        await retryPending()
        await autoSyncAppleMusic()
        await fillYouTubeIDs()
    }

    /// Find YouTube video IDs for songs that don't have one yet (so YouTube Music can play the whole list).
    func fillYouTubeIDs(limit: Int = 25) async {
        guard !demo else { return }
        // v2: re-pick official audio once for songs matched by the old "first result" logic.
        var redone = Set(UserDefaults.standard.stringArray(forKey: "ytTopV3") ?? [])
        let todo = songs.filter { $0.youtubeVideoID == nil || !redone.contains($0.id) }
        for s in todo.prefix(limit) {
            redone.insert(s.id)
            UserDefaults.standard.set(Array(redone), forKey: "ytTopV3")
            guard let vid = await YouTubeLookup.videoID(title: s.title, artist: s.artist),
                  let i = songs.firstIndex(where: { $0.id == s.id }) else { continue }
            guard songs[i].youtubeVideoID != vid else { continue }
            songs[i].youtubeVideoID = vid
            if let space = spaceOf(songs[i]), let zoneID = space.zoneID {
                await save(record(for: songs[i], zoneID: zoneID), in: space, overwrite: true)
            }
        }
    }

    /// Playlists + zones for the Share Extension (App Group).
    func writeSnapshot() {
        guard !demo else { return }
        var items: [Snapshot.Item] = []
        for sp in spaces {
            guard let z = sp.zoneID else { continue }
            for p in playlists(in: sp) {
                items.append(.init(id: p.id, name: p.name, emoji: p.emoji, color: p.color, spaceName: sp.name,
                                   spaceEmoji: sp.emoji, zoneName: z.zoneName, ownerName: z.ownerName, isOwner: sp.isOwner))
            }
        }
        if let last = lastPlaylistID, let i = items.firstIndex(where: { $0.id == last }) { items.insert(items.remove(at: i), at: 0) }
        Snapshot(myEmoji: myEmoji, myName: myName, myID: myID, lastPlaylistID: lastPlaylistID, playlists: items).save()
    }

    /// Apple Music listeners: keep every playlist mirrored in their library, quietly, on each refresh.
    private func autoSyncAppleMusic() async {
        guard myApp == .apple, MusicAuthorization.currentStatus == .authorized,
              Date().timeIntervalSince(lastAMSync) > 15 * 60 else { return }
        lastAMSync = .now
        for p in playlists {
            let list = songs(in: p)
            guard !list.isEmpty, amSyncedCounts[p.id] != list.count else { continue }
            if (try? await AppleMusicSync.sync(list, name: p.name, key: p.id)) != nil { amSyncedCounts[p.id] = list.count }
        }
    }

    /// CKAsset files are temporary; copy to caches so AsyncImage can keep reading them.
    private static func persistCover(_ asset: CKAsset?, id: String) -> URL? {
        guard let src = asset?.fileURL else { return nil }
        let dst = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("cover-\(id).jpg")
        guard let data = try? Data(contentsOf: src), !data.isEmpty else {
            return FileManager.default.fileExists(atPath: dst.path) ? dst : nil
        }
        if (try? Data(contentsOf: dst)) != data { try? data.write(to: dst, options: .atomic); ImageCache.forget(dst) }
        return dst
    }

    // MARK: Mutations (optimistic: UI first, cloud after)

    @discardableResult
    func createSpace(name: String, emoji: String) async -> Space {
        let zoneName = "space-" + UUID().uuidString
        var space = Space(id: zoneName, name: name, emoji: emoji, isOwner: true)
        guard !demo else { spaces.append(space); return space }
        let zoneID = CKRecordZone.ID(zoneName: zoneName)
        space.zoneID = zoneID
        spaces.append(space)
        do {
            _ = try await privateDB.save(CKRecordZone(zoneID: zoneID))
            let r = CKRecord(recordType: "Space", recordID: .init(recordName: "space", zoneID: zoneID))
            r["name"] = name; r["emoji"] = emoji; r["createdAt"] = Date()
            _ = try await privateDB.save(r)
        } catch { banner = "Couldn’t save. Check iCloud." }
        return space
    }

    @discardableResult
    func createPlaylist(in space: Space, name: String, emoji: String, color: String = "coral") async -> Playlist {
        let p = Playlist(spaceID: space.id, name: name, emoji: emoji, color: color)
        playlists.append(p)
        guard !demo, let zoneID = space.zoneID else { return p }
        pendingIDs.insert(p.id)
        if await save(playlistRecord(p, zoneID: zoneID), in: space) { pendingIDs.remove(p.id) }
        return p
    }

    /// Edit name / emoji / color / cover photo. coverData nil = keep, Data() = remove.
    func updatePlaylist(_ p: Playlist, name: String, emoji: String, color: String, coverData: Data?) async {
        guard let i = playlists.firstIndex(where: { $0.id == p.id }) else { return }
        playlists[i].name = name; playlists[i].emoji = emoji; playlists[i].color = color
        if let coverData {
            if coverData.isEmpty { playlists[i].coverURL = nil }
            else {
                let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("cover-\(p.id)-\(UUID().uuidString.prefix(6)).jpg")
                try? coverData.write(to: url)
                playlists[i].coverURL = url
            }
        }
        guard !demo, let space = space(of: p), let zoneID = space.zoneID else { return }
        let updated = playlists[i]
        let r = playlistRecord(updated, zoneID: zoneID)
        await save(r, in: space, overwrite: true)
    }

    func updateSpace(_ s: Space, name: String, emoji: String, color: String) async {
        guard let i = spaces.firstIndex(where: { $0.id == s.id }) else { return }
        spaces[i].name = name; spaces[i].emoji = emoji; spaces[i].color = color
        guard !demo, let zoneID = s.zoneID else { return }
        let r = CKRecord(recordType: "Space", recordID: .init(recordName: "space", zoneID: zoneID))
        r["name"] = name; r["emoji"] = emoji; r["color"] = color; r["createdAt"] = s.createdAt
        await save(r, in: s, overwrite: true)
    }

    /// Duplicate a playlist (with its songs) into another group.
    func copy(_ p: Playlist, to target: Space) async {
        let newP = await createPlaylist(in: target, name: p.name, emoji: p.emoji, color: p.color)
        for s in songs(in: p).reversed() {
            var c = s
            c.hearts = 0
            await add(c, to: newP, keepAuthor: true, celebrate: false)
        }
        banner = String(localized: "Copied to \(target.name)")
    }

    private func playlistRecord(_ p: Playlist, zoneID: CKRecordZone.ID) -> CKRecord {
        let r = CKRecord(recordType: "Playlist", recordID: .init(recordName: p.id, zoneID: zoneID))
        r["name"] = p.name; r["emoji"] = p.emoji; r["createdAt"] = p.createdAt; r["color"] = p.color
        if let u = p.coverURL { r["cover"] = CKAsset(fileURL: u) } else { r["cover"] = nil }
        return r
    }

    func deletePlaylist(_ p: Playlist) async {
        let removed = songs.filter { $0.playlistID == p.id }
        playlists.removeAll { $0.id == p.id }
        songs.removeAll { $0.playlistID == p.id }
        guard !demo, let space = space(of: p), let zoneID = space.zoneID else { return }
        let ids = [CKRecord.ID(recordName: p.id, zoneID: zoneID)] + removed.map { CKRecord.ID(recordName: $0.id, zoneID: zoneID) }
        _ = try? await db(for: space).modifyRecords(saving: [], deleting: ids)
    }

    func add(_ song: Song, to playlist: Playlist, keepAuthor: Bool = false, celebrate: Bool = true) async {
        var s = song
        s.id = UUID().uuidString
        s.playlistID = playlist.id
        if !keepAuthor || s.addedBy.isEmpty { s.addedBy = myEmoji; s.addedByID = myID }
        s.addedAt = .now
        s.position = (songs(in: playlist).first?.position ?? 0) - 1   // newest on top
        songs.append(s)
        pendingIDs.insert(s.id)
        lastPlaylistID = playlist.id
        let n = songs(in: playlist).count
        if celebrate, [10, 25, 50, 100, 200].contains(n) { celebration = n }
        guard !demo, let space = space(of: playlist), let zoneID = space.zoneID else { return }
        // Save first so it's on the server right away; fill the YouTube ID afterwards.
        if await save(record(for: s, zoneID: zoneID), in: space) { pendingIDs.remove(s.id) }
        if s.youtubeVideoID == nil, let vid = await YouTubeLookup.videoID(title: s.title, artist: s.artist),
           let i = songs.firstIndex(where: { $0.id == s.id }) {
            songs[i].youtubeVideoID = vid
            await save(record(for: songs[i], zoneID: zoneID), in: space, overwrite: true)
        }
    }

    func remove(_ song: Song) async {
        songs.removeAll { $0.id == song.id }
        guard !demo, let space = spaceOf(song), let zoneID = space.zoneID else { return }
        _ = try? await db(for: space).deleteRecord(withID: .init(recordName: song.id, zoneID: zoneID))
    }

    func restore(_ song: Song) async {
        songs.append(song)
        guard !demo, let space = spaceOf(song), let zoneID = space.zoneID else { return }
        await save(record(for: song, zoneID: zoneID), in: space)
    }

    func heart(_ song: Song) async {
        guard let i = songs.firstIndex(where: { $0.id == song.id }) else { return }
        songs[i].hearts += 1
        guard !demo, let space = spaceOf(song), let zoneID = space.zoneID else { return }
        await save(record(for: songs[i], zoneID: zoneID), in: space, overwrite: true)
    }

    /// Move a song to another playlist (same or different group).
    func move(_ song: Song, to target: Playlist) async {
        guard target.id != song.playlistID else { return }
        if space(of: target)?.id == spaceOf(song)?.id, let i = songs.firstIndex(where: { $0.id == song.id }) {
            songs[i].playlistID = target.id
            songs[i].position = (songs(in: target).first?.position ?? 0) - 1
            guard !demo, let space = space(of: target), let zoneID = space.zoneID else { return }
            await save(record(for: songs[i], zoneID: zoneID), in: space, overwrite: true)
        } else {
            await add(song, to: target, keepAuthor: true, celebrate: false)
            await remove(song)
        }
        banner = String(localized: "Moved to \(target.name)")
    }

    func updateNote(_ song: Song, note: String) async {
        guard let i = songs.firstIndex(where: { $0.id == song.id }) else { return }
        songs[i].note = note
        guard !demo, let space = spaceOf(songs[i]), let zoneID = space.zoneID else { return }
        await save(record(for: songs[i], zoneID: zoneID), in: space, overwrite: true)
    }

    /// Drag-to-reorder: rewrite positions 0,1,2… for the playlist.
    func reorder(_ playlist: Playlist, from: IndexSet, to: Int) async {
        var list = songs(in: playlist)
        list.move(fromOffsets: from, toOffset: to)
        var changed: [Song] = []
        for (n, s) in list.enumerated() {
            guard let i = songs.firstIndex(where: { $0.id == s.id }), songs[i].position != Double(n) else { continue }
            songs[i].position = Double(n)
            changed.append(songs[i])
        }
        guard !demo, let space = space(of: playlist), let zoneID = space.zoneID, !changed.isEmpty else { return }
        _ = try? await db(for: space).modifyRecords(saving: changed.map { record(for: $0, zoneID: zoneID) }, deleting: [], savePolicy: .allKeys)
    }

    func contains(_ song: Song, in playlist: Playlist) -> Bool {
        songs(in: playlist).contains {
            ($0.appleMusicID != nil && $0.appleMusicID == song.appleMusicID) ||
            ($0.title.lowercased() == song.title.lowercased() && $0.artist.lowercased() == song.artist.lowercased())
        }
    }

    // MARK: Sharing

    /// Returns an invite link for the whole space (all its playlists).
    func inviteURL(for space: Space) async throws -> URL {
        if demo { return URL(string: "https://www.icloud.com/share/demo")! }
        guard space.isOwner, let zoneID = space.zoneID else { throw ShareError.notOwner }
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        if let existing = try? await privateDB.record(for: shareID) as? CKShare, let url = existing.url { return url }
        let share = CKShare(recordZoneID: zoneID)
        share[CKShare.SystemFieldKey.title] = "\(space.emoji) \(space.name)"
        share.publicPermission = .readWrite
        // A zone-wide share needs the zone to exist on the server first.
        _ = try? await privateDB.save(CKRecordZone(zoneID: zoneID))
        let saved = try await privateDB.save(share) as? CKShare
        guard let url = saved?.url else { throw ShareError.noURL }
        return url
    }

    /// Wrap the iCloud link in our own page so it opens the app even inside KakaoTalk etc.
    static func friendlyInvite(_ icloud: URL) -> URL {
        let enc = icloud.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return URL(string: "https://taeahn1.github.io/ourplaylist/join.html#\(enc)")!
    }

    /// sharelist://join?u=<iCloud share URL> → join with the device's iCloud, no web login.
    func handle(_ url: URL) async {
        guard url.scheme == "sharelist", url.host == "join",
              let u = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "u" })?.value,
              let shareURL = URL(string: u) else { return }
        onboarded = true
        do {
            let md = try await container.shareMetadata(for: shareURL)
            await accept(md)
        } catch { banner = String(localized: "Couldn’t join. Try the link again.") }
    }

    func accept(_ metadata: CKShare.Metadata) async {
        do {
            _ = try await container.accept(metadata)
            await load()
            banner = "You joined \(metadata.share[CKShare.SystemFieldKey.title] as? String ?? "a Sharelist") 💕"
        } catch { banner = "Couldn’t join. Try the link again." }
    }

    func leave(_ space: Space) async {
        spaces.removeAll { $0.id == space.id }
        let ids = Set(playlists.filter { $0.spaceID == space.id }.map(\.id))
        playlists.removeAll { $0.spaceID == space.id }
        songs.removeAll { ids.contains($0.playlistID) }
        guard !demo, let zoneID = space.zoneID else { return }
        _ = try? await db(for: space).deleteRecordZone(withID: zoneID)
    }

    enum ShareError: LocalizedError {
        case notOwner, noURL
        var errorDescription: String? { "Couldn’t create an invite link." }
    }

    // MARK: Helpers

    func spaceOfSong(_ song: Song) -> Space? { spaceOf(song) }
    private func spaceOf(_ song: Song) -> Space? {
        playlists.first { $0.id == song.playlistID }.flatMap(space(of:))
    }
    func db(for space: Space) -> CKDatabase { space.isOwner ? privateDB : sharedDB }

    @discardableResult
    func save(_ r: CKRecord, in space: Space, overwrite: Bool = false) async -> Bool {
        for attempt in 0..<3 {
            do {
                let res = try await db(for: space).modifyRecords(saving: [r], deleting: [], savePolicy: .allKeys)
                if let e = res.saveResults[r.recordID], case .failure(let err) = e { throw err }
                return true
            } catch {
                let ck = error as? CKError
                if attempt < 2, ck?.code != .permissionFailure {
                    try? await Task.sleep(for: .seconds(ck?.retryAfterSeconds ?? Double(attempt + 1)))
                    continue
                }
                banner = String(localized: "Couldn’t sync. We’ll keep it on this phone.")
            }
        }
        return false
    }

    /// Retry anything the server hasn't confirmed yet (runs on every load).
    private func retryPending() async {
        for id in pendingIDs {
            if let p = playlists.first(where: { $0.id == id }), let sp = space(of: p), let z = sp.zoneID {
                if await save(playlistRecord(p, zoneID: z), in: sp) { pendingIDs.remove(id) }
            } else if let s = songs.first(where: { $0.id == id }), let sp = spaceOf(s), let z = sp.zoneID {
                if await save(record(for: s, zoneID: z), in: sp) { pendingIDs.remove(id) }
            } else { pendingIDs.remove(id) }
        }
    }

    private func record(for s: Song, zoneID: CKRecordZone.ID) -> CKRecord {
        let r = CKRecord(recordType: "Song", recordID: .init(recordName: s.id, zoneID: zoneID))
        r["playlist"] = s.playlistID
        r["title"] = s.title
        r["artist"] = s.artist
        r["artworkURL"] = s.artworkURL?.absoluteString
        r["appleMusicID"] = s.appleMusicID
        r["isrc"] = s.isrc
        r["youtubeVideoID"] = s.youtubeVideoID
        r["addedBy"] = s.addedBy
        r["addedByID"] = s.addedByID
        r["note"] = s.note
        r["addedAt"] = s.addedAt
        r["hearts"] = s.hearts
        r["position"] = s.position
        return r
    }

    private static func song(from r: CKRecord) -> Song? {
        guard let title = r["title"] as? String, let artist = r["artist"] as? String,
              let pid = r["playlist"] as? String else { return nil }
        return Song(id: r.recordID.recordName, playlistID: pid, title: title, artist: artist,
                    artworkURL: (r["artworkURL"] as? String).flatMap(URL.init(string:)),
                    appleMusicID: r["appleMusicID"] as? String, isrc: r["isrc"] as? String,
                    youtubeVideoID: r["youtubeVideoID"] as? String,
                    addedBy: r["addedBy"] as? String ?? "💕", addedByID: r["addedByID"] as? String ?? "", note: r["note"] as? String ?? "",
                    addedAt: r["addedAt"] as? Date ?? .now, hearts: r["hearts"] as? Int ?? 0,
                    position: r["position"] as? Double ?? 0)
    }
}
