import SwiftUI

// MARK: - Home: all groups

struct HomeView: View {
    @Environment(Store.self) private var store
    @Binding var path: [Route]
    @State private var showNew = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Sharelist").font(.ds(30, .bold)).foregroundStyle(DS.text)
                    .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 24)

                VStack(spacing: 12) {
                    ForEach(store.spaces) { space in
                        Button {
                            Haptic.tap()
                            path.append(.space(space.id))
                        } label: { SpaceCard(space: space) }
                        .buttonStyle(PressableStyle(scale: 0.98, dim: false))
                        .accessibilityIdentifier("space-\(space.id)")
                    }
                    Button { Haptic.tap(); showNew = true } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "plus").font(.ds(16, .bold))
                            Text("New group").font(.ds(16, .semibold))
                        }
                        .foregroundStyle(DS.text2)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(DS.line, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                    }
                    .buttonStyle(PressableStyle(scale: 0.98))
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 40)
        }
        .background(DS.bg)
        .refreshable { await store.load() }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showNew) {
            NameSheet(title: "New group", placeholder: "e.g. Us, Roommates", emojis: ["💕", "👯", "🏠", "🎓", "⚽️", "🎧", "🌙", "✨"]) { name, emoji in
                Task {
                    let s = await store.createSpace(name: name, emoji: emoji)
                    path.append(.space(s.id))
                }
            }
        }
    }
}

struct SpaceCard: View {
    @Environment(Store.self) private var store
    let space: Space

    var body: some View {
        let lists = store.playlists(in: space)
        HStack(spacing: 16) {
            Text(space.emoji).font(.system(size: 30))
                .frame(width: 60, height: 60)
                .background(DS.accentSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(space.name).font(.ds(18, .bold)).foregroundStyle(DS.text)
                HStack(spacing: 6) {
                    Text(lists.count == 1 ? LocalizedStringKey("1 playlist") : "\(lists.count) playlists")
                    Text("·")
                    HStack(spacing: 2) { ForEach(store.members(of: space), id: \.self) { Avatar(id: $0, size: 18) } }
                }
                .font(.ds(14, .medium)).foregroundStyle(DS.text3)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.ds(14, .bold)).foregroundStyle(DS.line)
        }
        .padding(16)
        .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Color(hex: 0x8A5A44).opacity(0.06), radius: 14, y: 4)
    }
}

// MARK: - Space: playlists of one group

struct SpaceView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let spaceID: String
    @Binding var path: [Route]
    @State private var showNew = false
    @State private var showInvite = false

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
                NavBar(showBack: store.spaces.count > 1 || path.count > 1) {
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
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("\(space.emoji) \(space.name)").font(.ds(30, .bold)).foregroundStyle(DS.text)
                    MemberRow(members: store.members(of: space))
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
        .sheet(isPresented: $showInvite) {
            InviteSheet(space: space)
                .presentationDetents([.height(420)])
                .presentationCornerRadius(28)
                .presentationDragIndicator(.visible)
        }
    }
}

struct MemberRow: View {
    let members: [String]
    var body: some View {
        HStack(spacing: -6) {
            ForEach(Array(members.enumerated()), id: \.offset) { _, m in
                Avatar(id: m, size: 26)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(.white))
                    .overlay(Circle().stroke(DS.bg, lineWidth: 2))
            }
        }
    }
}

struct PlaylistTile: View {
    @Environment(Store.self) private var store
    let playlist: Playlist

    var body: some View {
        let count = store.songs(in: playlist).count
        VStack(alignment: .leading, spacing: 10) {
            Mosaic(urls: store.covers(for: playlist), emoji: playlist.emoji)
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

/// 2x2 album-art collage; warm gradient + emoji when empty.
struct Mosaic: View {
    let urls: [URL]
    let emoji: String
    var radius: CGFloat = 20

    var body: some View {
        GeometryReader { g in
            let s = g.size.width
            ZStack {
                if urls.count >= 4 {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) { cell(urls[0], s / 2); cell(urls[1], s / 2) }
                        HStack(spacing: 0) { cell(urls[2], s / 2); cell(urls[3], s / 2) }
                    }
                } else if let u = urls.first {
                    cell(u, s)
                } else {
                    LinearGradient(colors: [Color(hex: 0xFFD6C7), Color(hex: 0xFFB3A7)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text(emoji).font(.system(size: s * 0.34))
                }
            }
            .frame(width: s, height: s)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(.black.opacity(0.04)))
            .shadow(color: Color(hex: 0x8A5A44).opacity(0.10), radius: 12, y: 6)
        }
    }

    private func cell(_ u: URL, _ size: CGFloat) -> some View {
        AsyncImage(url: u) { img in img.resizable().scaledToFill() } placeholder: { DS.fill }
            .frame(width: size, height: size).clipped()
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
