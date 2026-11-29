import Foundation
import CloudKit
import UserNotifications
import UIKit

/// One like = one record (id: like-<songID>-<userID>). One per person per song, removable.
struct Like: Identifiable, Hashable {
    var id: String
    var songID: String
    var playlistID: String
    var user: String
    var emoji: String
    var createdAt: Date = .now
}

/// Something someone else did, for the home feed and notifications.
struct Activity: Identifiable, Hashable {
    enum Kind: Hashable { case added, liked }
    var id: String
    var kind: Kind
    var who: String          // emoji / character id
    var songID: String
    var playlistID: String
    var date: Date
}

extension Store {
    // MARK: Identity

    /// Stable per-iCloud-user id (CloudKit user record name). Demo: fixed.
    func resolveMyID() async {
        if demo { myID = "me"; return }
        if let cached = UserDefaults.standard.string(forKey: "myID") { myID = cached }
        if let id = try? await container.userRecordID() {
            myID = id.recordName
            UserDefaults.standard.set(id.recordName, forKey: "myID")
        }
    }

    // MARK: Likes

    func likes(for song: Song) -> [Like] { likes.filter { $0.songID == song.id } }
    func iLiked(_ song: Song) -> Bool { likes.contains { $0.songID == song.id && $0.user == myID } }
    func likeCount(_ song: Song) -> Int { likes(for: song).count }

    func toggleLike(_ song: Song) async {
        let id = "like-\(song.id)-\(myID)"
        if let i = likes.firstIndex(where: { $0.id == id }) {
            likes.remove(at: i)
            guard !demo, let space = spaceOfSong(song), let zoneID = space.zoneID else { return }
            _ = try? await db(for: space).deleteRecord(withID: .init(recordName: id, zoneID: zoneID))
        } else {
            let l = Like(id: id, songID: song.id, playlistID: song.playlistID, user: myID, emoji: myEmoji)
            likes.append(l)
            guard !demo, let space = spaceOfSong(song), let zoneID = space.zoneID else { return }
            let r = CKRecord(recordType: "Like", recordID: .init(recordName: id, zoneID: zoneID))
            r["song"] = l.songID; r["playlist"] = l.playlistID; r["user"] = l.user; r["emoji"] = l.emoji; r["createdAt"] = l.createdAt
            await save(r, in: space, overwrite: true)
        }
    }

    static func like(from r: CKRecord) -> Like? {
        guard let song = r["song"] as? String, let user = r["user"] as? String else { return nil }
        return Like(id: r.recordID.recordName, songID: song, playlistID: r["playlist"] as? String ?? "",
                    user: user, emoji: r["emoji"] as? String ?? "💕", createdAt: r["createdAt"] as? Date ?? .now)
    }

    // MARK: Activity feed (others' recent adds and likes)

    var activity: [Activity] {
        let adds = songs.filter { $0.addedByID != myID && !$0.addedByID.isEmpty }
            .map { Activity(id: "a-\($0.id)", kind: .added, who: $0.addedBy, songID: $0.id, playlistID: $0.playlistID, date: $0.addedAt) }
        let mySongs = Set(songs.filter { $0.addedByID == myID }.map(\.id))
        let hearts = likes.filter { $0.user != myID && mySongs.contains($0.songID) }
            .map { Activity(id: "l-\($0.id)", kind: .liked, who: $0.emoji, songID: $0.songID, playlistID: $0.playlistID, date: $0.createdAt) }
        return (adds + hearts).sorted { $0.date > $1.date }
    }

    // MARK: Push → local notifications

    func setupSubscriptions() async {
        guard !demo, !UserDefaults.standard.bool(forKey: "subsReady") else { return }
        for (db, id) in [(privateDB, "private-changes"), (sharedDB, "shared-changes")] {
            let sub = CKDatabaseSubscription(subscriptionID: id)
            let info = CKSubscription.NotificationInfo()
            info.shouldSendContentAvailable = true
            sub.notificationInfo = info
            _ = try? await db.modifySubscriptions(saving: [sub], deleting: [])
        }
        UserDefaults.standard.set(true, forKey: "subsReady")
    }

    static func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            if ok { DispatchQueue.main.async { UIApplication.shared.registerForRemoteNotifications() } }
        }
    }

    /// Compare a fresh load with what we knew before and announce what others did.
    func announce(newSongs: [Song], newLikes: [Like], oldSongIDs: Set<String>, oldLikeIDs: Set<String>) {
        guard announceReady else { return }   // never on the very first load
        let mySongs = Set(newSongs.filter { $0.addedByID == myID }.map(\.id))
        for s in newSongs where !oldSongIDs.contains(s.id) && s.addedByID != myID && !s.addedByID.isEmpty {
            let pl = playlists.first { $0.id == s.playlistID }?.name ?? "Sharelist"
            let body = s.note.isEmpty ? String(localized: "\(s.addedBy) added “\(s.title)” to \(pl)")
                                      : String(localized: "\(s.addedBy) added “\(s.title)” — \(s.note)")
            Self.notify(id: s.id, title: pl, body: body, playlistID: s.playlistID)
        }
        for l in newLikes where !oldLikeIDs.contains(l.id) && l.user != myID && mySongs.contains(l.songID) {
            let title = newSongs.first { $0.id == l.songID }?.title ?? ""
            Self.notify(id: l.id, title: "💕", body: String(localized: "\(l.emoji) liked “\(title)”"), playlistID: l.playlistID)
        }
    }

    static func notify(id: String, title: String, body: String, playlistID: String) {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default
        c.userInfo = ["playlist": playlistID]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
    }
}
