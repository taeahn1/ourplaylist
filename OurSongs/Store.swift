import Foundation
import CloudKit
import Observation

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

    var onboarded: Bool { didSet { defaults.set(onboarded, forKey: "onboarded") } }
    var myEmoji: String { didSet { defaults.set(myEmoji, forKey: "myEmoji") } }
    var myApp: MusicApp { didSet { defaults.set(myApp.rawValue, forKey: "myApp") } }
    var lastPlaylistID: String? { didSet { defaults.set(lastPlaylistID, forKey: "lastPlaylist") } }

    let demo: Bool
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private lazy var container = CKContainer(identifier: "iCloud.io.github.taeahn1.sharelist.data")
    @ObservationIgnored private var privateDB: CKDatabase { container.privateCloudDatabase }
    @ObservationIgnored private var sharedDB: CKDatabase { container.sharedCloudDatabase }

    private init() {
        let args = ProcessInfo.processInfo.arguments
        demo = args.contains("-demo")
        if args.contains("-reset") {
            for k in ["onboarded", "myEmoji", "myApp", "lastPlaylist"] { UserDefaults.standard.removeObject(forKey: k) }
        }
        onboarded = defaults.bool(forKey: "onboarded")
        myEmoji = defaults.string(forKey: "myEmoji") ?? "🐰"
        myApp = MusicApp(rawValue: defaults.string(forKey: "myApp") ?? "") ?? .apple
        lastPlaylistID = defaults.string(forKey: "lastPlaylist")
        if demo {
            spaces = Demo.spaces; playlists = Demo.playlists; songs = Demo.songs
            if args.contains("-onboarded") { onboarded = true }
        }
    }

    // MARK: Queries

    func playlists(in space: Space) -> [Playlist] {
        playlists.filter { $0.spaceID == space.id }.sorted { $0.createdAt > $1.createdAt }
    }
    func songs(in playlist: Playlist) -> [Song] {
        songs.filter { $0.playlistID == playlist.id }.sorted { $0.addedAt > $1.addedAt }
    }
    func space(of playlist: Playlist) -> Space? { spaces.first { $0.id == playlist.spaceID } }
    func members(of space: Space) -> [String] {
        let ids = Set(playlists(in: space).map(\.id))
        var seen: [String] = []
        for s in songs where ids.contains(s.playlistID) && !seen.contains(s.addedBy) { seen.append(s.addedBy) }
        if !seen.contains(myEmoji) { seen.insert(myEmoji, at: 0) }
        return Array(seen.prefix(8))
    }
    func covers(for playlist: Playlist) -> [URL] {
        Array(songs(in: playlist).compactMap(\.artworkURL).prefix(4))
    }

    // MARK: Load

    func load() async {
        guard !demo else { return }
        isLoading = true
        defer { isLoading = false }
        var newSpaces: [Space] = [], newPlaylists: [Playlist] = [], newSongs: [Song] = []
        for (db, owner) in [(privateDB, true), (sharedDB, false)] {
            guard let zones = try? await db.allRecordZones() else { continue }
            for zone in zones where zone.zoneID.zoneName != CKRecordZone.ID.defaultZoneName {
                guard let changes = try? await db.recordZoneChanges(inZoneWith: zone.zoneID, since: nil) else { continue }
                var space = Space(id: zone.zoneID.zoneName, name: "Shared", emoji: "💕", isOwner: owner, zoneID: zone.zoneID)
                for (_, result) in changes.modificationResultsByID {
                    guard let rec = try? result.get().record else { continue }
                    switch rec.recordType {
                    case "Space":
                        space.name = rec["name"] as? String ?? space.name
                        space.emoji = rec["emoji"] as? String ?? space.emoji
                        space.createdAt = rec["createdAt"] as? Date ?? rec.creationDate ?? .now
                    case "Playlist":
                        newPlaylists.append(Playlist(id: rec.recordID.recordName, spaceID: space.id,
                                                     name: rec["name"] as? String ?? "",
                                                     emoji: rec["emoji"] as? String ?? "🎵",
                                                     createdAt: rec["createdAt"] as? Date ?? .now))
                    case "Song":
                        if let s = Self.song(from: rec) { newSongs.append(s) }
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
        spaces = newSpaces.sorted { $0.createdAt < $1.createdAt }
        playlists = newPlaylists
        songs = newSongs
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
    func createPlaylist(in space: Space, name: String, emoji: String) async -> Playlist {
        let p = Playlist(spaceID: space.id, name: name, emoji: emoji)
        playlists.append(p)
        guard !demo, let zoneID = space.zoneID else { return p }
        let r = CKRecord(recordType: "Playlist", recordID: .init(recordName: p.id, zoneID: zoneID))
        r["name"] = name; r["emoji"] = emoji; r["createdAt"] = p.createdAt
        await save(r, in: space)
        return p
    }

    func renamePlaylist(_ p: Playlist, name: String, emoji: String) async {
        guard let i = playlists.firstIndex(of: p) else { return }
        playlists[i].name = name; playlists[i].emoji = emoji
        guard !demo, let space = space(of: p), let zoneID = space.zoneID else { return }
        let r = CKRecord(recordType: "Playlist", recordID: .init(recordName: p.id, zoneID: zoneID))
        r["name"] = name; r["emoji"] = emoji; r["createdAt"] = p.createdAt
        await save(r, in: space, overwrite: true)
    }

    func deletePlaylist(_ p: Playlist) async {
        let removed = songs.filter { $0.playlistID == p.id }
        playlists.removeAll { $0.id == p.id }
        songs.removeAll { $0.playlistID == p.id }
        guard !demo, let space = space(of: p), let zoneID = space.zoneID else { return }
        let ids = [CKRecord.ID(recordName: p.id, zoneID: zoneID)] + removed.map { CKRecord.ID(recordName: $0.id, zoneID: zoneID) }
        _ = try? await db(for: space).modifyRecords(saving: [], deleting: ids)
    }

    func add(_ song: Song, to playlist: Playlist) async {
        var s = song
        s.id = UUID().uuidString
        s.playlistID = playlist.id
        s.addedBy = myEmoji
        s.addedAt = .now
        songs.append(s)
        lastPlaylistID = playlist.id
        guard !demo, let space = space(of: playlist), let zoneID = space.zoneID else { return }
        await save(record(for: s, zoneID: zoneID), in: space)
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
        let saved = try await privateDB.save(share) as? CKShare
        guard let url = saved?.url else { throw ShareError.noURL }
        return url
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

    private func spaceOf(_ song: Song) -> Space? {
        playlists.first { $0.id == song.playlistID }.flatMap(space(of:))
    }
    private func db(for space: Space) -> CKDatabase { space.isOwner ? privateDB : sharedDB }

    private func save(_ r: CKRecord, in space: Space, overwrite: Bool = false) async {
        do {
            _ = try await db(for: space).modifyRecords(saving: [r], deleting: [],
                                                       savePolicy: overwrite ? .allKeys : .ifServerRecordUnchanged)
        } catch { banner = "Couldn’t sync. We’ll keep it on this phone." }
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
        r["note"] = s.note
        r["addedAt"] = s.addedAt
        r["hearts"] = s.hearts
        return r
    }

    private static func song(from r: CKRecord) -> Song? {
        guard let title = r["title"] as? String, let artist = r["artist"] as? String,
              let pid = r["playlist"] as? String else { return nil }
        return Song(id: r.recordID.recordName, playlistID: pid, title: title, artist: artist,
                    artworkURL: (r["artworkURL"] as? String).flatMap(URL.init(string:)),
                    appleMusicID: r["appleMusicID"] as? String, isrc: r["isrc"] as? String,
                    youtubeVideoID: r["youtubeVideoID"] as? String,
                    addedBy: r["addedBy"] as? String ?? "💕", note: r["note"] as? String ?? "",
                    addedAt: r["addedAt"] as? Date ?? .now, hearts: r["hearts"] as? Int ?? 0)
    }
}
