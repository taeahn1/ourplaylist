import SwiftUI

struct PlaylistView: View {
    @Environment(SongStore.self) private var store
    @State private var showAdd = false
    @State private var showSync = false
    @State private var selected: Song?
    @State private var toast: String?
    @State private var scrolled = false

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                        .padding(.horizontal, 24)
                        .padding(.top, 12)
                        .padding(.bottom, 28)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: OffsetKey.self, value: g.frame(in: .named("scroll")).minY)
                        })

                    if store.songs.isEmpty {
                        emptyState
                    } else {
                        LazyVStack(spacing: 4) {
                            ForEach(store.songs) { song in
                                SongRow(song: song) {
                                    Haptic.tap()
                                    selected = song
                                }
                                .transition(.asymmetric(
                                    insertion: .move(edge: .top).combined(with: .opacity),
                                    removal: .opacity.combined(with: .scale(scale: 0.95))))
                                .contextMenu {
                                    Button(role: .destructive) {
                                        Task { await store.remove(song) }
                                    } label: { Label("삭제", systemImage: "trash") }
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        .animation(DS.spring, value: store.songs)
                    }
                    Color.clear.frame(height: 120)
                }
            }
            .coordinateSpace(name: "scroll")
            .onPreferenceChange(OffsetKey.self) { y in
                let s = y < -40
                if s != scrolled { withAnimation(.easeOut(duration: 0.2)) { scrolled = s } }
            }
            .refreshable { await store.refresh() }
            .safeAreaInset(edge: .top) { topBar }

            BottomCTA {
                PrimaryButton(title: "노래 추가하기") { showAdd = true }
                    .accessibilityIdentifier("addButton")
            }
        }
        .background(DS.bg)
        .task { await store.refresh() }
        .sheet(isPresented: $showAdd) {
            AddSongView { added in
                toast = "‘\(added.title)’을 추가했어요"
            }
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(28)
        }
        .sheet(item: $selected) { song in
            SongDetailView(song: song)
                .presentationDetents([.height(560)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
        }
        .sheet(isPresented: $showSync) {
            SyncSheet { message in toast = message }
                .presentationDetents([.height(380)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
        }
        .toast($toast)
    }

    private var topBar: some View {
        HStack {
            Text("우리 노래")
                .font(.ds(17, .semibold)).foregroundStyle(DS.text)
                .opacity(scrolled ? 1 : 0)
            Spacer()
            Button { Haptic.tap(); showSync = true } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.ds(17, .semibold)).foregroundStyle(DS.text2)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(PressableStyle(scale: 0.88))
            .accessibilityIdentifier("syncButton")
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .frame(maxWidth: .infinity)
        .background(DS.bg.opacity(scrolled ? 0.96 : 0))
        .overlay(alignment: .bottom) { DS.line.frame(height: 0.5).opacity(scrolled ? 1 : 0) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("우리 노래")
                .font(.ds(30, .bold)).foregroundStyle(DS.text)
            HStack(spacing: 6) {
                Text("\(store.songs.count)곡").monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(DS.spring, value: store.songs.count)
                Text("·")
                Text(members)
            }
            .font(.ds(16, .medium)).foregroundStyle(DS.text3)
        }
    }

    private var members: String {
        let set = NSOrderedSet(array: store.songs.map(\.addedBy) + [store.myEmoji])
        return (set.array as? [String] ?? []).prefix(4).joined(separator: " ")
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Text("🎧").font(.system(size: 56))
            Text("아직 노래가 없어요").font(.ds(19, .bold)).foregroundStyle(DS.text)
            Text("둘이 함께 듣고 싶은 노래를\n첫 번째로 추가해 보세요")
                .font(.ds(15)).foregroundStyle(DS.text3).multilineTextAlignment(.center).lineSpacing(3)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }
}

private struct OffsetKey: PreferenceKey {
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
                    Text(song.note.isEmpty ? song.artist : "\(song.artist) · \(song.note)")
                        .font(.ds(14)).foregroundStyle(DS.text3).lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(song.addedBy).font(.system(size: 18))
                    if song.hearts > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "heart.fill").font(.system(size: 10, weight: .bold))
                            Text("\(song.hearts)").font(.ds(12, .semibold)).monospacedDigit()
                        }
                        .foregroundStyle(DS.accent)
                    }
                }
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}
