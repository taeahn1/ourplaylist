import Foundation

/// Small snapshot the main app writes into the App Group so the Share Extension
/// can show your playlists and write straight to the right iCloud zone.
struct Snapshot: Codable {
    struct Item: Codable, Identifiable, Hashable {
        var id: String          // playlist id
        var name: String
        var emoji: String
        var color: String
        var spaceName: String
        var spaceEmoji: String
        var zoneName: String
        var ownerName: String
        var isOwner: Bool
    }
    var myEmoji: String
    var myName: String = ""
    var myID: String
    var lastPlaylistID: String?
    var playlists: [Item]

    static let group = "group.io.github.taeahn1.sharelist"
    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("snapshot.json")
    }
    static func load() -> Snapshot? {
        guard let u = url, let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: d)
    }
    func save() {
        guard let u = Self.url, let d = try? JSONEncoder().encode(self) else { return }
        try? d.write(to: u, options: .atomic)
    }
}
