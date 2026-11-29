import Foundation

struct Song: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var title: String
    var artist: String
    var artworkURL: URL?
    var appleMusicID: String?
    var youtubeVideoID: String?
    var addedBy: String
    var note: String = ""
    var addedAt: Date = .now
    var hearts: Int = 0

    var appleMusicURL: URL? {
        appleMusicID.flatMap { URL(string: "https://music.apple.com/kr/song/\($0)") }
    }

    var youtubeMusicURL: URL {
        if let v = youtubeVideoID, let u = URL(string: "https://music.youtube.com/watch?v=\(v)") { return u }
        let q = "\(title) \(artist)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return URL(string: "https://music.youtube.com/search?q=\(q)")!
    }
}

extension Song {
    static let samples: [Song] = [
        Song(title: "Love wins all", artist: "아이유", appleMusicID: nil, addedBy: "🐰", note: "처음 같이 들은 노래", hearts: 2),
        Song(title: "밤양갱", artist: "비비 (BIBI)", appleMusicID: nil, addedBy: "🐻", note: "드라이브할 때"),
        Song(title: "Supernova", artist: "aespa", appleMusicID: nil, addedBy: "🐰", hearts: 1),
        Song(title: "Ditto", artist: "NewJeans", appleMusicID: nil, addedBy: "🐻"),
    ]
}
