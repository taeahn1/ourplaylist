import SwiftUI
import MusicKit
import Combine

/// One-tap play. Apple Music listeners play inside Sharelist (queue continues through the playlist);
/// everyone else jumps straight into their own app.
@MainActor
@Observable
final class Player {
    static let shared = Player()

    var nowTitle: String?
    var nowArtist: String?
    var nowArtwork: URL?
    var nowSongID: String?
    var isPlaying = false
    var visible: Bool { nowTitle != nil }

    @ObservationIgnored private let player = ApplicationMusicPlayer.shared
    @ObservationIgnored private var bag = Set<AnyCancellable>()
    @ObservationIgnored private var ids: [String: String] = [:]   // Apple Music ID → our song id

    private init() {
        player.state.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }.store(in: &bag)
        player.queue.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }.store(in: &bag)
    }

    /// Returns false if we should fall back to opening the user's music app.
    func play(_ list: [Song], startingAt song: Song, app: MusicApp, open: (URL) -> Void) async {
        Haptic.tap()
        guard app == .apple else { open(app == .youtube ? song.url(for: .youtube) : song.url(for: app)); return }
        guard await MusicAuthorization.request() == .authorized else { open(song.url(for: .apple)); return }

        let playable = list.filter { $0.appleMusicID != nil }
        guard let start = playable.firstIndex(where: { $0.id == song.id }) else { open(song.url(for: .apple)); return }
        let ordered = Array(playable[start...]) + Array(playable[..<start])
        do {
            let itemIDs: [MusicItemID] = ordered.compactMap { s in s.appleMusicID.map { MusicItemID($0) } }
            let req = MusicCatalogResourceRequest<MusicKit.Song>(matching: \.id, memberOf: itemIDs)
            let found: [MusicKit.Song] = Array(try await req.response().items)
            var byID: [String: MusicKit.Song] = [:]
            for f in found { byID[f.id.rawValue] = f }
            let items = ordered.compactMap { $0.appleMusicID.flatMap { byID[$0] } }
            guard !items.isEmpty else { open(song.url(for: .apple)); return }
            ids = Dictionary(ordered.compactMap { s in s.appleMusicID.map { ($0, s.id) } }, uniquingKeysWith: { a, _ in a })
            player.queue = ApplicationMusicPlayer.Queue(for: items)
            try await player.play()
            refresh()
        } catch {
            open(song.url(for: .apple))   // no subscription / region issue → open Music app
        }
    }

    func toggle() {
        Haptic.soft()
        Task {
            if player.state.playbackStatus == .playing { player.pause() } else { try? await player.play() }
            refresh()
        }
    }

    func next() {
        Haptic.soft()
        Task { try? await player.skipToNextEntry(); refresh() }
    }

    func stop() {
        player.stop()
        nowTitle = nil; nowSongID = nil; isPlaying = false
    }

    private func refresh() {
        isPlaying = player.state.playbackStatus == .playing
        guard let e = player.queue.currentEntry else { return }
        nowTitle = e.title
        nowArtist = e.subtitle
        nowArtwork = e.artwork?.url(width: 200, height: 200)
        if case .song(let s) = e.item { nowSongID = ids[s.id.rawValue] }
    }
}

struct MiniPlayer: View {
    @Environment(Player.self) private var player

    var body: some View {
        HStack(spacing: 12) {
            Artwork(url: player.nowArtwork, size: 44, radius: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(player.nowTitle ?? "").font(.ds(15, .semibold)).foregroundStyle(DS.text).lineLimit(1)
                Text(player.nowArtist ?? "").font(.ds(13)).foregroundStyle(DS.text3).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20, weight: .semibold)).foregroundStyle(DS.text)
                    .frame(width: 40, height: 40)
                    .contentTransition(.symbolEffect(.replace))
            }
            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(DS.text)
                    .frame(width: 40, height: 40)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.6), lineWidth: 0.5))
        .shadow(color: Color(hex: 0x8A5A44).opacity(0.15), radius: 16, y: 6)
        .padding(.horizontal, 16)
        .accessibilityIdentifier("miniPlayer")
    }
}
