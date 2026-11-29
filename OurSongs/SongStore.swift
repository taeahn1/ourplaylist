import Foundation
import CloudKit
import Observation

/// Shared list stored in the CloudKit public DB, scoped by a room code both partners enter.
/// Launch with `-demo` (UI tests / simulator) to use in-memory samples.
@MainActor
@Observable
final class SongStore {
    var songs: [Song] = []
    var roomCode: String { didSet { UserDefaults.standard.set(roomCode, forKey: "roomCode") } }
    var myEmoji: String { didSet { UserDefaults.standard.set(myEmoji, forKey: "myEmoji") } }
    var errorMessage: String?
    var isLoading = false
    let demo: Bool

    @ObservationIgnored
    private lazy var db = CKContainer(identifier: "iCloud.io.github.taeahn1.sharelist").publicCloudDatabase

    init() {
        let args = ProcessInfo.processInfo.arguments
        demo = args.contains("-demo")
        if args.contains("-reset") {
            UserDefaults.standard.removeObject(forKey: "roomCode")
        }
        roomCode = UserDefaults.standard.string(forKey: "roomCode") ?? ""
        myEmoji = UserDefaults.standard.string(forKey: "myEmoji") ?? "🐰"
        if demo { songs = Song.samples }
    }

    func refresh() async {
        guard !demo, !roomCode.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        let q = CKQuery(recordType: "Song", predicate: NSPredicate(format: "room == %@", roomCode))
        q.sortDescriptors = [NSSortDescriptor(key: "addedAt", ascending: false)]
        do {
            let (results, _) = try await db.records(matching: q)
            songs = results.compactMap { try? $0.1.get() }.compactMap(Self.song(from:))
        } catch {
            errorMessage = "목록을 불러오지 못했어요"
        }
    }

    func contains(appleMusicID: String?) -> Bool {
        guard let appleMusicID else { return false }
        return songs.contains { $0.appleMusicID == appleMusicID }
    }

    func add(_ song: Song) async {
        var s = song
        s.addedBy = myEmoji
        s.addedAt = .now
        songs.insert(s, at: 0)
        guard !demo else { return }
        do { _ = try await db.save(record(for: s)) }
        catch { errorMessage = "저장하지 못했어요" }
    }

    func remove(_ song: Song) async {
        songs.removeAll { $0.id == song.id }
        guard !demo else { return }
        _ = try? await db.deleteRecord(withID: CKRecord.ID(recordName: song.id))
    }

    func toggleHeart(_ song: Song) async {
        guard let i = songs.firstIndex(where: { $0.id == song.id }) else { return }
        songs[i].hearts += 1
        guard !demo else { return }
        let hearts = songs[i].hearts
        if let rec = try? await db.record(for: CKRecord.ID(recordName: song.id)) {
            rec["hearts"] = hearts
            _ = try? await db.save(rec)
        }
    }

    func leaveRoom() {
        roomCode = ""
        songs = []
    }

    private func record(for s: Song) -> CKRecord {
        let r = CKRecord(recordType: "Song", recordID: CKRecord.ID(recordName: s.id))
        r["room"] = roomCode
        r["title"] = s.title
        r["artist"] = s.artist
        r["artworkURL"] = s.artworkURL?.absoluteString
        r["appleMusicID"] = s.appleMusicID
        r["youtubeVideoID"] = s.youtubeVideoID
        r["addedBy"] = s.addedBy
        r["note"] = s.note
        r["addedAt"] = s.addedAt
        r["hearts"] = s.hearts
        return r
    }

    private static func song(from r: CKRecord) -> Song? {
        guard let title = r["title"] as? String, let artist = r["artist"] as? String else { return nil }
        return Song(
            id: r.recordID.recordName,
            title: title,
            artist: artist,
            artworkURL: (r["artworkURL"] as? String).flatMap(URL.init(string:)),
            appleMusicID: r["appleMusicID"] as? String,
            youtubeVideoID: r["youtubeVideoID"] as? String,
            addedBy: r["addedBy"] as? String ?? "💕",
            note: r["note"] as? String ?? "",
            addedAt: r["addedAt"] as? Date ?? .now,
            hearts: r["hearts"] as? Int ?? 0
        )
    }
}
