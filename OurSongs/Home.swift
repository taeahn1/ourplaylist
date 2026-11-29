import SwiftUI

/// Main screen: greeting → continue listening → what your people did → your groups.
struct HomeView: View {
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    @Binding var path: [Route]
    @State private var showNew = false
    @State private var appear = false
    @State private var showSettings = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                header
                if !store.iCloudAvailable { iCloudCard }
                if let last = continuePlaylist { continueCard(last) }
                feed
                groups
            }
            .padding(.bottom, 48)
            .opacity(appear ? 1 : 0)
            .offset(y: appear ? 0 : 10)
        }
        .background(DS.bg)
        .refreshable { await store.load() }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { withAnimation(DS.spring.delay(0.05)) { appear = true } }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showNew) {
            NameSheet(title: "New group", placeholder: "e.g. Us, Roommates",
                      emojis: ["💕", "👯", "🏠", "🎓", "⚽️", "🎧", "🌙", "✨"]) { name, emoji in
                Task {
                    let s = await store.createSpace(name: name, emoji: emoji)
                    path.append(.space(s.id))
                }
            }
        }
    }

    // MARK: Header

    private var greeting: LocalizedStringKey {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greeting).font(.ds(16, .medium)).foregroundStyle(DS.text3)
                Text("What are we\nlistening to?").font(.ds(30, .bold)).foregroundStyle(DS.text).lineSpacing(2)
            }
            Spacer()
            Button { Haptic.tap(); showSettings = true } label: {
                Avatar(id: store.myEmoji, size: 58)
                    .padding(6)
                    .background(Circle().fill(DS.accentSoft))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "gearshape.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(DS.text2)
                            .frame(width: 24, height: 24).background(Circle().fill(.white))
                            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
                    }
                    .rotationEffect(.degrees(appear ? 0 : -12))
            }
            .buttonStyle(PressableStyle(scale: 0.9, dim: false))
            .accessibilityIdentifier("settingsButton")
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
    }

    private var iCloudCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "icloud.slash").font(.ds(20, .semibold)).foregroundStyle(DS.accent)
            VStack(alignment: .leading, spacing: 6) {
                Text("Turn on iCloud to sync").font(.ds(16, .bold)).foregroundStyle(DS.text)
                Text("Sharelist saves and shares your playlists with iCloud. Sign in to iCloud in Settings, then come back.")
                    .font(.ds(14)).foregroundStyle(DS.text2).fixedSize(horizontal: false, vertical: true)
                Button {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                } label: {
                    Text("Open Settings").font(.ds(14, .bold)).foregroundStyle(DS.accent)
                }
                .padding(.top, 2)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.accentSoft, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 20)
    }

    // MARK: Continue

    private var continuePlaylist: Playlist? {
        if let id = store.lastPlaylistID, let p = store.playlists.first(where: { $0.id == id }) { return p }
        return store.playlists.max { store.songs(in: $0).count < store.songs(in: $1).count }
    }

    private func continueCard(_ p: Playlist) -> some View {
        let count = store.songs(in: p).count
        return Button { Haptic.tap(); open(p) } label: {
            HStack(spacing: 16) {
                Mosaic(playlist: p, store: store, radius: 18).frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Continue").font(.ds(13, .semibold)).foregroundStyle(DS.accent)
                    Text(p.name).font(.ds(19, .bold)).foregroundStyle(DS.text).lineLimit(1)
                    HStack(spacing: 5) {
                        Text(count == 1 ? LocalizedStringKey("1 song") : "\(count) songs")
                        if let s = store.space(of: p) { Text("·"); Text("\(s.emoji) \(s.name)") }
                    }
                    .font(.ds(13, .medium)).foregroundStyle(DS.text3).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 46, height: 46).background(DS.accent, in: Circle())
                    .shadow(color: DS.accent.opacity(0.35), radius: 10, y: 4)
            }
            .padding(14)
            .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: Color(hex: 0x8A5A44).opacity(0.08), radius: 18, y: 6)
        }
        .buttonStyle(PressableStyle(scale: 0.98, dim: false))
        .padding(.horizontal, 20)
        .accessibilityIdentifier("continueCard")
    }

    // MARK: Feed

    private var feed: some View {
        let items = Array(store.activity.prefix(6))
        return VStack(alignment: .leading, spacing: 14) {
            sectionTitle("New from your people")
            if items.isEmpty {
                HStack(spacing: 14) {
                    Avatar(id: "🐻", size: 40).opacity(0.6)
                    Text("When someone adds or likes a song,\nit shows up here.")
                        .font(.ds(14)).foregroundStyle(DS.text3).lineSpacing(2)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.fill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal, 20)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, a in
                        if let song = store.songs.first(where: { $0.id == a.songID }) {
                            FeedRow(activity: a, song: song,
                                    playlist: store.playlists.first { $0.id == a.playlistID }) {
                                Haptic.tap()
                                if let p = store.playlists.first(where: { $0.id == a.playlistID }) { open(p) }
                            }
                            if i < items.count - 1 { DS.line.frame(height: 0.5).padding(.leading, 74) }
                        }
                    }
                }
                .padding(.vertical, 6)
                .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: Color(hex: 0x8A5A44).opacity(0.06), radius: 14, y: 4)
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: Groups

    private var groups: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Your groups")
            VStack(spacing: 16) {
                ForEach(store.spaces) { space in GroupCard(space: space, path: $path) }
                Button { Haptic.tap(); showNew = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus").font(.ds(16, .bold))
                        Text("New group").font(.ds(16, .semibold))
                    }
                    .foregroundStyle(DS.text2)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(DS.line, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                }
                .buttonStyle(PressableStyle(scale: 0.98))
            }
            .padding(.horizontal, 20)
        }
    }

    private func sectionTitle(_ t: LocalizedStringKey) -> some View {
        Text(t).font(.ds(19, .bold)).foregroundStyle(DS.text).padding(.horizontal, 24)
    }

    private func open(_ p: Playlist) {
        store.lastPlaylistID = p.id
        path = [.space(p.spaceID), .playlist(p.id)]
    }
}

struct FeedRow: View {
    @Environment(Store.self) private var store
    let activity: Activity
    private var who: Person {
        activity.kind == .liked
            ? (store.likes.first { "l-\($0.id)" == activity.id }.map { store.person($0.user, fallbackEmoji: $0.emoji) } ?? Person(id: "", name: "", emoji: activity.who))
            : store.author(of: song)
    }
    let song: Song
    let playlist: Playlist?
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    Artwork(url: song.artworkURL, size: 48, radius: 12)
                    Avatar(id: who.emoji, size: 24)
                        .background(Circle().fill(.white).frame(width: 27, height: 27))
                        .offset(x: 6, y: 6)
                }
                .padding(.trailing, 4)
                VStack(alignment: .leading, spacing: 3) {
                    Group {
                        if activity.kind == .liked {
                            Text("\(who.displayName) liked \(Text(song.title).fontWeight(.semibold).foregroundStyle(DS.text))")
                        } else {
                            Text("\(who.displayName) added \(Text(song.title).fontWeight(.semibold).foregroundStyle(DS.text))")
                        }
                    }
                    .font(.ds(15)).foregroundStyle(DS.text2).lineLimit(1)
                    if activity.kind == .added, !song.note.isEmpty {
                        Text("“\(song.note)”").font(.ds(14, .medium)).foregroundStyle(DS.text).lineLimit(2)
                    }
                    HStack(spacing: 4) {
                        if let playlist { Text(playlist.name) ; Text("·") }
                        Text(activity.date, format: .relative(presentation: .named))
                    }
                    .font(.ds(12, .medium)).foregroundStyle(DS.text3).lineLimit(1)
                }
                Spacer(minLength: 0)
                if activity.kind == .liked {
                    Image(systemName: "heart.fill").font(.system(size: 14)).foregroundStyle(DS.accent).padding(.top, 4)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}

struct GroupCard: View {
    @Environment(Store.self) private var store
    let space: Space
    @Binding var path: [Route]

    var body: some View {
        let lists = store.playlists(in: space)
        VStack(alignment: .leading, spacing: 14) {
            Button { Haptic.tap(); path.append(.space(space.id)) } label: {
                HStack(spacing: 12) {
                    Text(space.emoji).font(.system(size: 24))
                        .frame(width: 46, height: 46)
                        .background(Palette.gradient(space.color).opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(space.name).font(.ds(17, .bold)).foregroundStyle(DS.text)
                        HStack(spacing: 2) {
                            ForEach(store.members(of: space), id: \.self) { Avatar(id: $0, size: 18) }
                            Text(lists.count == 1 ? LocalizedStringKey("· 1 playlist") : "· \(lists.count) playlists")
                                .font(.ds(13, .medium)).foregroundStyle(DS.text3).padding(.leading, 4)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.ds(14, .bold)).foregroundStyle(DS.line)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.98, dim: false))
            .accessibilityIdentifier("space-\(space.id)")

            if !lists.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(lists) { p in
                            Button {
                                Haptic.tap()
                                store.lastPlaylistID = p.id
                                path = [.space(space.id), .playlist(p.id)]
                            } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    Mosaic(playlist: p, store: store, radius: 16).frame(width: 112, height: 112)
                                    Text(p.name).font(.ds(13, .semibold)).foregroundStyle(DS.text).lineLimit(1)
                                        .frame(width: 112, alignment: .leading)
                                }
                            }
                            .buttonStyle(PressableStyle(scale: 0.95, dim: false))
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(16)
        .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color(hex: 0x8A5A44).opacity(0.06), radius: 14, y: 4)
    }
}
