import SwiftUI

struct PlaylistView: View {
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    let playlistID: String

    @State private var showAdd = false
    @State private var selected: Song?
    @State private var toast: String?
    @State private var undo: Song?
    @State private var scrolled = false
    @State private var syncing = false

    private var playlist: Playlist? { store.playlists.first { $0.id == playlistID } }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let playlist { content(playlist) }
        }
        .background(DS.bg)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { store.lastPlaylistID = playlistID }
        .toast($toast)
    }

    @ViewBuilder
    private func content(_ playlist: Playlist) -> some View {
        let list = store.songs(in: playlist)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(playlist, list)
                    .background(GeometryReader { g in
                        Color.clear.preference(key: OffsetKey.self, value: g.frame(in: .named("scroll")).minY)
                    })

                if list.isEmpty {
                    emptyState
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(list) { song in
                            SongRow(song: song) { Haptic.tap(); selected = song }
                                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                                        removal: .opacity))
                                .contextMenu {
                                    ForEach(MusicApp.allCases) { a in
                                        Button { openURL(song.url(for: a)) } label: { Label("Open in \(a.name)", systemImage: a.symbol) }
                                    }
                                    Divider()
                                    Button(role: .destructive) { delete(song) } label: { Label("Remove", systemImage: "trash") }
                                }
                        }
                    }
                    .padding(.horizontal, 20)
                    .animation(DS.spring, value: list)
                }
                Color.clear.frame(height: 120)
            }
        }
        .coordinateSpace(name: "scroll")
        .onPreferenceChange(OffsetKey.self) { y in
            let s = y < -70
            if s != scrolled { withAnimation(.easeOut(duration: 0.18)) { scrolled = s } }
        }
        .refreshable { await store.load() }
        .safeAreaInset(edge: .top, spacing: 0) {
            NavBar(title: scrolled ? playlist.name : nil) { EmptyView() }
                .background(DS.bg.opacity(scrolled ? 0.97 : 0).ignoresSafeArea())
                .overlay(alignment: .bottom) { DS.line.frame(height: 0.5).opacity(scrolled ? 1 : 0) }
        }
        .overlay(alignment: .bottom) {
            BottomCTA {
                PrimaryButton(title: "Add a song") { showAdd = true }
                    .accessibilityIdentifier("addButton")
            }
        }
        .sheet(isPresented: $showAdd) {
            AddSongView(playlist: playlist) { added in toast = String(localized: "Added “\(added.title)”") }
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
        }
        .sheet(item: $selected) { song in
            SongSheet(song: song)
                .presentationDetents([.height(600)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
        }
        .overlay(alignment: .bottom) {
            if let u = undo {
                HStack {
                    Text("Removed “\(u.title)”").lineLimit(1)
                    Spacer()
                    Button("Undo") {
                        Haptic.tap()
                        Task { await store.restore(u) }
                        withAnimation(DS.spring) { undo = nil }
                    }
                    .font(.ds(15, .bold)).foregroundStyle(Color(hex: 0xFFB3A7))
                }
                .font(.ds(15, .medium)).foregroundStyle(.white)
                .padding(.horizontal, 20).frame(height: 54)
                .background(Color(hex: 0x3A302B).opacity(0.96), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 20).padding(.bottom, 92)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: u.id) {
                    try? await Task.sleep(for: .seconds(5))
                    withAnimation(DS.spring) { undo = nil }
                }
            }
        }
        .animation(DS.spring, value: undo)
    }

    private func header(_ playlist: Playlist, _ list: [Song]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 16) {
                Mosaic(urls: store.covers(for: playlist), emoji: playlist.emoji, radius: 18)
                    .frame(width: 108, height: 108)
                VStack(alignment: .leading, spacing: 6) {
                    Text(playlist.name).font(.ds(26, .bold)).foregroundStyle(DS.text).lineLimit(2)
                    HStack(spacing: 6) {
                        Text(list.count == 1 ? LocalizedStringKey("1 song") : "\(list.count) songs")
                            .contentTransition(.numericText()).animation(DS.spring, value: list.count)
                        if let s = store.space(of: playlist) {
                            Text("·")
                            Text("\(s.emoji) \(s.name)")
                        }
                    }
                    .font(.ds(14, .medium)).foregroundStyle(DS.text3)
                }
                Spacer(minLength: 0)
            }
            if !list.isEmpty {
                HStack(spacing: 10) {
                    Button { playAll(list) } label: {
                        HStack(spacing: 7) {
                            if syncing { ProgressView().tint(.white).scaleEffect(0.8) }
                            else { Image(systemName: "play.fill").font(.ds(14, .bold)) }
                            Text("Play in \(store.myApp.name)").font(.ds(15, .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(DS.text, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("playAll")
                }
                .padding(.top, 20)
            }
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 20)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Text("🎧").font(.system(size: 52))
            Text("No songs yet").font(.ds(19, .bold)).foregroundStyle(DS.text)
            Text("Add the first one —\nor share a song from any music app.")
                .font(.ds(15)).foregroundStyle(DS.text3).multilineTextAlignment(.center).lineSpacing(3)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
    }

    private func delete(_ song: Song) {
        Haptic.soft()
        Task { await store.remove(song) }
        undo = song
    }

    private func playAll(_ list: [Song]) {
        Haptic.tap()
        switch store.myApp {
        case .apple:
            guard let p = playlist else { return }
            syncing = true
            Task {
                do {
                    let n = try await AppleMusicSync.sync(list, name: p.name)
                    Haptic.success()
                    toast = n == 0 ? String(localized: "Ready in Apple Music") : String(localized: "Added \(n) songs to Apple Music")
                    if let u = URL(string: "music://") { openURL(u) }
                } catch {
                    Haptic.error()
                    toast = error.localizedDescription
                }
                syncing = false
            }
        case .youtube:
            openURL(YouTubeExport.queueURL(list))
        case .spotify:
            if let first = list.first { openURL(first.url(for: .spotify)) }
        }
    }
}

struct OffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct SongRow: View {
    let song: Song
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                Artwork(url: song.artworkURL, size: 54, radius: 12)
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.title).font(.ds(16, .semibold)).foregroundStyle(DS.text).lineLimit(1)
                    Text(song.artist).font(.ds(14)).foregroundStyle(DS.text3).lineLimit(1)
                    if !song.note.isEmpty {
                        Text("“\(song.note)”").font(.ds(13, .medium)).foregroundStyle(DS.text2).lineLimit(1)
                            .padding(.top, 1)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 4) {
                    Avatar(id: song.addedBy, size: 26)
                    if song.hearts > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "heart.fill").font(.system(size: 10, weight: .bold))
                            Text("\(song.hearts)").font(.ds(12, .semibold)).monospacedDigit()
                        }
                        .foregroundStyle(DS.accent)
                    }
                }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}
