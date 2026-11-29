import SwiftUI

struct PlaylistView: View {
    @Environment(Store.self) private var store
    @Environment(Player.self) private var player
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let playlistID: String

    @State private var showAdd = false
    @State private var selected: Song?
    @State private var toast: String?
    @State private var undo: Song?
    @State private var scrolled = false
    @State private var syncing = false
    @State private var showEdit = false
    @State private var confirmDelete = false
    @State private var importText: String?
    @State private var clipboardHasLink = false
    @State private var reordering = false
    @State private var moving: Song?
    @State private var editingNote: Song?

    private var playlist: Playlist? { store.playlists.first { $0.id == playlistID } }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let playlist { content(playlist) }
        }
        .background(DS.bg)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { store.lastPlaylistID = playlistID; checkClipboard() }
        .onChange(of: phase) { _, p in if p == .active { checkClipboard() } }
        .toast($toast)
        .overlay {
            if let n = store.celebration {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea().onTapGesture { store.celebration = nil }
                    Celebration(count: n)
                }
                .transition(.opacity)
                .task { try? await Task.sleep(for: .seconds(2.6)); withAnimation(DS.spring) { store.celebration = nil } }
            }
        }
        .animation(DS.spring, value: store.celebration)
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ playlist: Playlist) -> some View {
        let list = store.songs(in: playlist)
        List {
            header(playlist, list)
                .background(GeometryReader { g in
                    Color.clear.preference(key: OffsetKey.self, value: g.frame(in: .named("scroll")).minY)
                })
                .plainRow()

            if list.isEmpty {
                emptyState.plainRow()
            } else {
                ForEach(list) { song in
                    SongRow(song: song,
                            author: store.author(of: song),
                            likes: store.likes(for: song).map(\.emoji),
                            liked: store.iLiked(song),
                            playing: player.nowSongID == song.id && player.visible,
                            reordering: reordering,
                            onPlay: { play(song, in: list) },
                            onTap: { Haptic.tap(); selected = song })
                        .plainRow(horizontal: 20)
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button { like(song) } label: {
                                Label(store.iLiked(song) ? "Unlike" : "Like", systemImage: store.iLiked(song) ? "heart.slash.fill" : "heart.fill")
                            }
                            .tint(DS.accent)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { delete(song) } label: { Label("Remove", systemImage: "trash.fill") }
                            Button { moving = song } label: { Label("Move", systemImage: "folder.fill") }
                                .tint(Color(hex: 0x8B95A1))
                        }
                        .contextMenu {
                            Button { play(song, in: list) } label: { Label("Play", systemImage: "play.fill") }
                            Button { like(song) } label: {
                                Label(store.iLiked(song) ? "Unlike" : "Like", systemImage: store.iLiked(song) ? "heart.slash" : "heart")
                            }
                            if song.addedByID == store.myID || song.addedByID.isEmpty {
                                Button { editingNote = song } label: { Label(song.note.isEmpty ? "Add a note" : "Edit note", systemImage: "text.bubble") }
                            }
                            Button { moving = song } label: { Label("Move to…", systemImage: "folder") }
                            Menu {
                                ForEach(MusicApp.allCases) { a in
                                    Button { openURL(song.url(for: a)) } label: { Label(a.name, systemImage: a.symbol) }
                                }
                            } label: { Label("Open in…", systemImage: "arrow.up.forward.app") }
                            Divider()
                            Button { report(song) } label: { Label("Report", systemImage: "exclamationmark.bubble") }
                            Button(role: .destructive) { delete(song) } label: { Label("Remove", systemImage: "trash") }
                        } preview: {
                            SongPreview(song: song)
                        }
                }
                .onMove { from, to in
                    Haptic.soft()
                    Task { await store.reorder(playlist, from: from, to: to) }
                }
            }
            Color.clear.frame(height: player.visible ? 190 : 120).plainRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, .constant(reordering ? .active : .inactive))
        .animation(DS.spring, value: list)
        .coordinateSpace(name: "scroll")
        .onPreferenceChange(OffsetKey.self) { y in
            let s = y < -70
            if s != scrolled { withAnimation(.easeOut(duration: 0.18)) { scrolled = s } }
        }
        .refreshable { await store.load() }
        .safeAreaInset(edge: .top, spacing: 0) { topBar(playlist) }
        .overlay(alignment: .bottom) { bottom }
        .sheet(isPresented: $showAdd) {
            AddSongView(playlist: playlist) { added in toast = added.artist.isEmpty ? added.title : String(localized: "Added “\(added.title)”") }
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
        }
        .sheet(isPresented: $showEdit) {
            EditSheet(title: "Edit playlist", name: playlist.name, emoji: playlist.emoji, color: playlist.color,
                      coverURL: playlist.coverURL, emojis: ["🎵", "🚗", "🌧", "☕️", "🌙", "💍", "🏖", "🔥", "🌸", "🎧", "✈️", "🍷"],
                      allowPhoto: true) { n, e, c, cover in
                Task { await store.updatePlaylist(playlist, name: n, emoji: e, color: c, coverData: cover) }
            }
        }
        .sheet(item: Binding(get: { importText.map { ImportText(text: $0) } }, set: { importText = $0?.text })) { it in
            ImportSheet(playlist: playlist, text: it.text) { msg in toast = msg }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
        }
        .sheet(item: $moving) { song in
            MoveSheet(song: song, from: playlist) { target in Task { await store.move(song, to: target) } }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
        }
        .sheet(item: $editingNote) { song in
            NoteSheet(song: song) { note in Task { await store.updateNote(song, note: note) } }
                .presentationDetents([.height(300)])
                .presentationCornerRadius(28)
        }
        .sheet(item: $selected) { song in
            SongSheet(song: song, onPlay: { play(song, in: list) }, onEditNote: { editingNote = song })
                .presentationDetents([.height(620)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
        }
        .alert("Delete “\(playlist.name)”?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { Task { await store.deletePlaylist(playlist) }; dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Songs in this playlist will be removed for everyone in the group.") }
    }

    // MARK: Pieces

    private func topBar(_ playlist: Playlist) -> some View {
        NavBar(title: scrolled ? playlist.name : nil) {
            if reordering {
                Button { Haptic.tap(); withAnimation(DS.spring) { reordering = false } } label: {
                    Text("Done").font(.ds(16, .bold)).foregroundStyle(DS.accent).padding(.horizontal, 10).frame(height: 44)
                }
            } else {
                Menu {
                    Button { showEdit = true } label: { Label("Edit playlist", systemImage: "pencil") }
                    Button { withAnimation(DS.spring) { reordering = true } } label: { Label("Reorder songs", systemImage: "arrow.up.arrow.down") }
                    let others = store.spaces.filter { $0.id != playlist.spaceID }
                    if !others.isEmpty {
                        Menu {
                            ForEach(others) { sp in
                                Button("\(sp.emoji) \(sp.name)") { Task { await store.copy(playlist, to: sp) } }
                            }
                        } label: { Label("Copy to group", systemImage: "doc.on.doc") }
                    }
                    if store.myApp == .apple {
                        Button { saveToAppleMusic() } label: { Label("Save to Apple Music", systemImage: "square.and.arrow.down") }
                    }
                    Divider()
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete playlist", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").font(.ds(18, .bold)).foregroundStyle(DS.text)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("playlistMenu")
            }
        }
        .background(DS.bg.opacity(scrolled ? 0.97 : 0).ignoresSafeArea())
        .overlay(alignment: .bottom) { DS.line.frame(height: 0.5).opacity(scrolled ? 1 : 0) }
    }

    private var bottom: some View {
        VStack(spacing: 10) {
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
                .padding(.horizontal, 20)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: u.id) {
                    try? await Task.sleep(for: .seconds(5))
                    withAnimation(DS.spring) { undo = nil }
                }
            }
            if clipboardHasLink {
                PasteCard { text in
                    clipboardHasLink = false
                    importText = text
                } onClose: { withAnimation(DS.spring) { clipboardHasLink = false } }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if player.visible { MiniPlayer().transition(.move(edge: .bottom).combined(with: .opacity)) }
            if !reordering {
                BottomCTA {
                    PrimaryButton(title: "Add a song") { showAdd = true }
                        .accessibilityIdentifier("addButton")
                }
            }
        }
        .animation(DS.spring, value: clipboardHasLink)
        .animation(DS.spring, value: undo)
        .animation(DS.spring, value: player.visible)
        .animation(DS.spring, value: reordering)
    }

    private func header(_ playlist: Playlist, _ list: [Song]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 16) {
                Mosaic(playlist: playlist, store: store, radius: 18)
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
                            Text(store.myApp == .apple ? LocalizedStringKey("Play") : "Play in \(store.myApp.name)")
                                .font(.ds(15, .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(DS.text, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("playAll")

                    Button { shuffle(list) } label: {
                        Image(systemName: "shuffle").font(.ds(16, .bold)).foregroundStyle(DS.text)
                            .frame(width: 52, height: 46)
                            .background(DS.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(.top, 20)

                if store.myApp == .apple {
                    Button { Haptic.tap(); saveToAppleMusic() } label: {
                        HStack(spacing: 8) {
                            if syncing { ProgressView().scaleEffect(0.8) }
                            else { Image(systemName: "plus.square.on.square").font(.ds(15, .semibold)) }
                            Text("Save to Apple Music").font(.ds(15, .semibold))
                        }
                        .foregroundStyle(Color(hex: 0xFA2D48))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color(hex: 0xFA2D48).opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(syncing)
                    .padding(.top, 10)
                    .accessibilityIdentifier("saveAppleMusic")
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 12)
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

    // MARK: Actions

    private func play(_ song: Song, in list: [Song]) {
        Task {
            await player.play(list, startingAt: song, app: store.myApp) { openURL($0) }
            if let e = player.lastError { toast = String(localized: "Couldn’t play here: \(e)"); player.lastError = nil }
        }
        toast = String(localized: "Opening in \(store.myApp.name)")
    }

    private func playAll(_ list: [Song]) {
        guard let first = list.first else { return }
        switch store.myApp {
        case .apple: play(first, in: list)
        case .youtube: Haptic.tap(); Task { openURL(await YouTubeExport.musicQueueURL(list)) }
        case .spotify: play(first, in: list)
        }
    }

    private func shuffle(_ list: [Song]) {
        let s = list.shuffled()
        guard let first = s.first else { return }
        if store.myApp == .youtube { Haptic.tap(); Task { openURL(await YouTubeExport.musicQueueURL(s)) } } else { play(first, in: s) }
    }

    private func like(_ song: Song) {
        Haptic.soft()
        Task { await store.toggleLike(song) }
    }

    private func saveToAppleMusic() {
        guard let p = playlist else { return }
        syncing = true
        Task {
            do {
                let r = try await AppleMusicSync.syncDetailed(store.songs(in: p), name: p.name, key: p.id)
                Haptic.success()
                if r.missing > 0 { toast = String(localized: "Added \(r.added) songs to Apple Music (\(r.missing) not found)") }
                else { toast = r.added == 0 ? String(localized: "Ready in Apple Music") : String(localized: "Added \(r.added) songs to Apple Music") }
            } catch {
                Haptic.error()
                toast = error.localizedDescription
            }
            syncing = false
        }
    }

    private func checkClipboard() {
        Task {
            let pats = (try? await UIPasteboard.general.detectedPatterns(for: [\.probableWebURL])) ?? []
            let has = pats.contains(\.probableWebURL)
            let stamp = UIPasteboard.general.changeCount
            guard has, stamp != UserDefaults.standard.integer(forKey: "dismissedPaste") else { return }
            UserDefaults.standard.set(stamp, forKey: "dismissedPaste")
            withAnimation(DS.spring) { clipboardHasLink = true }
        }
    }

    private func report(_ song: Song) {
        var c = URLComponents(string: "https://github.com/taeahn1/ourplaylist/issues/new")!
        c.queryItems = [.init(name: "title", value: "Report: \(song.title)"),
                        .init(name: "body", value: "Song: \(song.title) — \(song.artist)\nNote: \(song.note)\nReason: ")]
        if let u = c.url { openURL(u) }
    }

    private func delete(_ song: Song) {
        Haptic.soft()
        Task { await store.remove(song) }
        undo = song
    }
}

struct ImportText: Identifiable { let text: String; var id: String { text } }

struct OffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

extension View {
    /// List row without separators/insets/background, so the list looks like our custom design.
    func plainRow(horizontal: CGFloat = 0) -> some View {
        self.listRowInsets(EdgeInsets(top: 0, leading: horizontal, bottom: 0, trailing: horizontal))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

// MARK: - Row

struct SongRow: View {
    let song: Song
    var author: Person? = nil
    var likes: [String] = []
    var liked: Bool = false
    var playing: Bool = false
    var reordering: Bool = false
    var onPlay: () -> Void = {}
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: onTap) {
                HStack(spacing: 14) {
                    ZStack {
                        Artwork(url: song.artworkURL, size: 54, radius: 12)
                        if playing {
                            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.35)).frame(width: 54, height: 54)
                            Image(systemName: "waveform").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                                .symbolEffect(.variableColor.iterative, isActive: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(song.title).font(.ds(16, .semibold)).foregroundStyle(playing ? DS.accent : DS.text).lineLimit(1)
                        HStack(spacing: 5) {
                            Avatar(id: author?.emoji ?? song.addedBy, size: 16)
                            if let n = author?.name, !n.isEmpty {
                                Text(n).font(.ds(13, .semibold)).foregroundStyle(DS.text2).lineLimit(1)
                                Text("·").font(.ds(13)).foregroundStyle(DS.text3)
                            }
                            Text(song.artist).font(.ds(14)).foregroundStyle(DS.text3).lineLimit(1)
                        }
                        if !song.note.isEmpty {
                            Text("“\(song.note)”").font(.ds(13, .medium)).foregroundStyle(DS.text2).lineLimit(1)
                                .padding(.top, 1)
                        }
                    }
                    Spacer(minLength: 4)
                    if !likes.isEmpty {
                        HStack(spacing: 2) {
                            Image(systemName: liked ? "heart.fill" : "heart").font(.system(size: 11, weight: .bold))
                            Text("\(likes.count)").font(.ds(12, .semibold)).monospacedDigit()
                        }
                        .foregroundStyle(DS.accent)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !reordering {
                Button(action: onPlay) {
                    Image(systemName: playing ? "speaker.wave.2.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(playing ? .white : DS.accent)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(playing ? DS.accent : DS.accentSoft))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(PressableStyle(scale: 0.85, dim: false))
                .accessibilityLabel("Play \(song.title)")
            }
        }
        .padding(.vertical, 8)
    }
}

/// Long-press preview card.
struct SongPreview: View {
    let song: Song
    var body: some View {
        VStack(spacing: 12) {
            Artwork(url: song.artworkURL, size: 220, radius: 20)
            VStack(spacing: 3) {
                Text(song.title).font(.ds(18, .bold)).foregroundStyle(DS.text)
                Text(song.artist).font(.ds(14)).foregroundStyle(DS.text3)
            }
            if !song.note.isEmpty {
                HStack(spacing: 6) {
                    Avatar(id: song.addedBy, size: 20)
                    Text(song.note).font(.ds(14, .medium)).foregroundStyle(DS.text2)
                }
            }
        }
        .padding(20)
        .frame(width: 280)
        .background(DS.bg)
    }
}

// MARK: - Move / note sheets

struct MoveSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let song: Song
    let from: Playlist
    let onPick: (Playlist) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Move “\(song.title)”").font(.ds(22, .bold)).foregroundStyle(DS.text).lineLimit(2).padding(.top, 32)
                ForEach(store.spaces) { space in
                    let lists = store.playlists(in: space).filter { $0.id != from.id }
                    if !lists.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(space.emoji) \(space.name)").font(.ds(14, .semibold)).foregroundStyle(DS.text3)
                            ForEach(lists) { p in
                                Button { Haptic.success(); onPick(p); dismiss() } label: {
                                    HStack(spacing: 12) {
                                        Mosaic(playlist: p, store: store, radius: 10).frame(width: 44, height: 44)
                                        Text(p.name).font(.ds(16, .semibold)).foregroundStyle(DS.text)
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.ds(13, .bold)).foregroundStyle(DS.line)
                                    }
                                    .padding(.vertical, 4).contentShape(Rectangle())
                                }
                                .buttonStyle(RowPressStyle())
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 24)
        }
        .background(DS.bg)
    }
}

struct NoteSheet: View {
    @Environment(\.dismiss) private var dismiss
    let song: Song
    let onSave: (String) -> Void
    @State private var note = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("A note for “\(song.title)”").font(.ds(20, .bold)).foregroundStyle(DS.text).lineLimit(2).padding(.top, 32)
            VStack(spacing: 8) {
                TextField("e.g. reminds me of you", text: $note, axis: .vertical)
                    .font(.ds(18, .medium)).foregroundStyle(DS.text).lineLimit(1...3)
                    .focused($focused)
                Rectangle().fill(focused ? DS.accent : DS.line).frame(height: focused ? 2 : 1)
            }
            Spacer()
            PrimaryButton(title: "Save") {
                Haptic.success()
                onSave(note.trimmingCharacters(in: .whitespacesAndNewlines))
                dismiss()
            }
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 24)
        .background(DS.bg)
        .onAppear { note = song.note; focused = true }
    }
}
