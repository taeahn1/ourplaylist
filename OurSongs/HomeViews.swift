import SwiftUI

// MARK: - Space: playlists of one group

struct SpaceView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let spaceID: String
    @Binding var path: [Route]
    @State private var showNew = false
    @State private var showInvite = false
    @State private var showEdit = false
    @State private var confirmLeave = false

    private var space: Space? { store.spaces.first { $0.id == spaceID } }
    private let cols = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14)]

    var body: some View {
        Group {
            if let space { content(space) } else { Color.clear }
        }
        .background(DS.bg)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func content(_ space: Space) -> some View {
        let lists = store.playlists(in: space)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                NavBar(showBack: true) {
                    Button { Haptic.tap(); showInvite = true } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "person.badge.plus").font(.ds(14, .semibold))
                            Text("Invite").font(.ds(15, .semibold))
                        }
                        .foregroundStyle(DS.accent)
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(DS.accentSoft, in: Capsule())
                    }
                    .buttonStyle(PressableStyle(scale: 0.93))
                    .accessibilityIdentifier("inviteButton")
                    Menu {
                        Button { showEdit = true } label: { Label("Edit group", systemImage: "pencil") }
                        Divider()
                        Button(role: .destructive) { confirmLeave = true } label: {
                            Label(space.isOwner ? "Delete group" : "Leave group", systemImage: space.isOwner ? "trash" : "rectangle.portrait.and.arrow.right")
                        }
                    } label: {
                        Image(systemName: "ellipsis").font(.ds(18, .bold)).foregroundStyle(DS.text)
                            .frame(width: 40, height: 44).contentShape(Rectangle())
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("\(space.emoji) \(space.name)").font(.ds(30, .bold)).foregroundStyle(DS.text)
                    MemberRow(people: store.people(in: space))
                }
                .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 24)

                LazyVGrid(columns: cols, spacing: 18) {
                    ForEach(lists) { p in
                        Button {
                            Haptic.tap()
                            path.append(.playlist(p.id))
                        } label: { PlaylistTile(playlist: p) }
                        .buttonStyle(PressableStyle(scale: 0.96, dim: false))
                        .accessibilityIdentifier("playlist-\(p.id)")
                        .contextMenu {
                            Button(role: .destructive) { Task { await store.deletePlaylist(p) } } label: {
                                Label("Delete playlist", systemImage: "trash")
                            }
                        }
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                    }
                    Button { Haptic.tap(); showNew = true } label: { NewPlaylistTile() }
                        .buttonStyle(PressableStyle(scale: 0.96))
                        .accessibilityIdentifier("newPlaylist")
                }
                .padding(.horizontal, 20)
                .animation(DS.spring, value: lists)
            }
            .padding(.bottom, 40)
        }
        .refreshable { await store.load() }
        .sheet(isPresented: $showNew) {
            NameSheet(title: "New playlist", placeholder: "e.g. Late night drive",
                      emojis: ["🎵", "🚗", "🌧", "☕️", "🌙", "💍", "🏖", "🔥"]) { name, emoji in
                Task {
                    let p = await store.createPlaylist(in: space, name: name, emoji: emoji)
                    path.append(.playlist(p.id))
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            EditSheet(title: "Edit group", name: space.name, emoji: space.emoji, color: space.color,
                      emojis: ["💕", "👯", "🏠", "🎓", "⚽️", "🎧", "🌙", "✨", "🐾", "🍻"], allowPhoto: false) { n, e, c, _ in
                Task { await store.updateSpace(space, name: n, emoji: e, color: c) }
            }
        }
        .alert(space.isOwner ? "Delete “\(space.name)”?" : "Leave “\(space.name)”?", isPresented: $confirmLeave) {
            Button(space.isOwner ? "Delete" : "Leave", role: .destructive) { Task { await store.leave(space) }; dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(space.isOwner ? "This removes the group and its playlists for everyone." : "You can rejoin with an invite link.")
        }
        .sheet(isPresented: $showInvite) {
            InviteSheet(space: space)
                .presentationDetents([.height(420)])
                .presentationCornerRadius(28)
                .presentationDragIndicator(.visible)
        }
    }
}

struct MemberRow: View {
    let people: [Person]
    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: -6) {
                ForEach(people) { p in
                    Avatar(id: p.emoji, size: 26)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(.white))
                        .overlay(Circle().stroke(DS.bg, lineWidth: 2))
                }
            }
            Text(people.map(\.displayName).joined(separator: ", "))
                .font(.ds(14, .medium)).foregroundStyle(DS.text3).lineLimit(1)
        }
    }
}

struct PlaylistTile: View {
    @Environment(Store.self) private var store
    let playlist: Playlist

    var body: some View {
        let count = store.songs(in: playlist).count
        VStack(alignment: .leading, spacing: 10) {
            Mosaic(playlist: playlist, store: store)
                .aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name).font(.ds(16, .semibold)).foregroundStyle(DS.text).lineLimit(1)
                Text(count == 1 ? LocalizedStringKey("1 song") : "\(count) songs").font(.ds(13, .medium)).foregroundStyle(DS.text3)
            }
            .padding(.horizontal, 2)
        }
    }
}

struct NewPlaylistTile: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(DS.fill)
                .aspectRatio(1, contentMode: .fit)
                .overlay(
                    Image(systemName: "plus").font(.system(size: 28, weight: .semibold)).foregroundStyle(DS.text3)
                )
            Text("New playlist").font(.ds(16, .semibold)).foregroundStyle(DS.text2).padding(.horizontal, 2)
            Text(" ").font(.ds(13))
        }
    }
}

/// Cover: custom photo > 2x2 album-art collage > palette gradient + emoji.
struct Mosaic: View {
    let urls: [URL]
    let emoji: String
    var radius: CGFloat = 20
    var color: String = "coral"
    var cover: URL? = nil

    init(urls: [URL], emoji: String, radius: CGFloat = 20, color: String = "coral", cover: URL? = nil) {
        self.urls = urls; self.emoji = emoji; self.radius = radius; self.color = color; self.cover = cover
    }
    init(playlist p: Playlist, store: Store, radius: CGFloat = 20) {
        self.init(urls: store.covers(for: p), emoji: p.emoji, radius: radius, color: p.color, cover: p.coverURL)
    }

    var body: some View {
        GeometryReader { g in
            let s = g.size.width
            ZStack {
                // Base layer: never looks empty, even while images load or if they fail.
                Palette.gradient(color)
                Text(emoji).font(.system(size: s * 0.34))
                if let cover, let img = ImageCache.load(cover) {
                    Image(uiImage: img).resizable().scaledToFill().frame(width: s, height: s).clipped()
                } else if urls.count >= 4 {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) { cell(urls[0], s / 2); cell(urls[1], s / 2) }
                        HStack(spacing: 0) { cell(urls[2], s / 2); cell(urls[3], s / 2) }
                    }
                } else if let u = urls.first {
                    cell(u, s)
                }
            }
            .frame(width: s, height: s)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(.black.opacity(0.04)))
            .shadow(color: Color(hex: 0x8A5A44).opacity(0.10), radius: 12, y: 6)
        }
    }

    private func cell(_ u: URL, _ size: CGFloat) -> some View {
        RemoteImage(url: u).frame(width: size, height: size).clipped()
    }
}

/// Minimal top bar: back chevron + trailing content.
struct NavBar<Trailing: View>: View {
    @Environment(\.dismiss) private var dismiss
    var showBack = true
    var title: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack {
            if showBack {
                Button { Haptic.tap(); dismiss() } label: {
                    Image(systemName: "chevron.left").font(.ds(20, .semibold)).foregroundStyle(DS.text)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.88))
                .accessibilityIdentifier("back")
            }
            if let title {
                Text(title).font(.ds(17, .semibold)).foregroundStyle(DS.text).lineLimit(1)
            }
            Spacer()
            trailing
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
    }
}

/// Decoded cover photos, so lists and transitions don't re-read JPEGs every frame.
/// Cached network image with retries; transparent (shows the layer below) until it loads.
struct RemoteImage: View {
    let url: URL
    @State private var img: UIImage?
    var body: some View {
        ZStack { if let img { Image(uiImage: img).resizable().scaledToFill().transition(.opacity) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: url) {
                if let c = ImageCache.remote(url) { img = c; return }
                for attempt in 0..<4 {
                    if let (d, _) = try? await URLSession.shared.data(from: url), let i = UIImage(data: d)?.preparingForDisplay() {
                        ImageCache.storeRemote(i, url)
                        withAnimation(.easeOut(duration: 0.2)) { img = i }
                        return
                    }
                    if Task.isCancelled { return }
                    try? await Task.sleep(for: .seconds(Double(attempt + 1)))
                }
            }
    }
}

enum ImageCache {
    private static let cache = NSCache<NSString, UIImage>()
    static func forget(_ url: URL) { cache.removeObject(forKey: url.path as NSString) }
    static func remote(_ url: URL) -> UIImage? { cache.object(forKey: url.absoluteString as NSString) }
    static func storeRemote(_ i: UIImage, _ url: URL) { cache.setObject(i, forKey: url.absoluteString as NSString) }
    static func load(_ url: URL) -> UIImage? {
        if let i = cache.object(forKey: url.path as NSString) { return i }
        guard let i = UIImage(contentsOfFile: url.path)?.preparingForDisplay() else { return nil }
        cache.setObject(i, forKey: url.path as NSString)
        return i
    }
}
