import SwiftUI

// MARK: - Song sheet

struct SongSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    let song: Song
    var onPlay: () -> Void = {}
    var onEditNote: () -> Void = {}
    @State private var burst = 0

    private var current: Song { store.songs.first { $0.id == song.id } ?? song }

    var body: some View {
        VStack(spacing: 0) {
            Artwork(url: current.artworkURL, size: 220, radius: 26)
                .shadow(color: Color(hex: 0x8A5A44).opacity(0.22), radius: 28, y: 14)
                .padding(.top, 40)

            VStack(spacing: 6) {
                Text(current.title).font(.ds(23, .bold)).foregroundStyle(DS.text).multilineTextAlignment(.center)
                Text(current.artist).font(.ds(16)).foregroundStyle(DS.text3)
            }
            .padding(.top, 26).padding(.horizontal, 28)

            if !current.note.isEmpty {
                HStack(spacing: 8) {
                    Avatar(id: store.author(of: current).emoji, size: 22)
                    Text(current.note).foregroundStyle(DS.text2)
                }
                .font(.ds(15, .medium))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(DS.fill, in: Capsule())
                .padding(.top, 16)
            } else {
                HStack(spacing: 6) {
                    Avatar(id: store.author(of: current).emoji, size: 22)
                    Text("\(store.author(of: current).displayName) added this").font(.ds(14, .medium)).foregroundStyle(DS.text3)
                }
                .padding(.top, 14)
            }

            if current.addedByID == store.myID || current.addedByID.isEmpty {
                Button { dismiss(); onEditNote() } label: {
                    Label(current.note.isEmpty ? "Add a note" : "Edit note", systemImage: "square.and.pencil")
                        .font(.ds(13, .semibold)).foregroundStyle(DS.text3)
                }
                .padding(.top, 8)
            }

            let likers = store.likes(for: current).map { store.person($0.user, fallbackEmoji: $0.emoji) }
            if !likers.isEmpty {
                HStack(spacing: 6) {
                    HStack(spacing: -6) { ForEach(likers) { Avatar(id: $0.emoji, size: 22) } }
                    Text("\(likers.map(\.displayName).joined(separator: ", ")) liked this")
                        .font(.ds(13, .medium)).foregroundStyle(DS.text3).lineLimit(1)
                }
                .padding(.top, 12)
            }

            Spacer(minLength: 20)

            HStack(spacing: 10) {
                let liked = store.iLiked(current)
                Button {
                    Haptic.soft()
                    if !liked { burst += 1 }
                    Task { await store.toggleLike(current) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: liked ? "heart.fill" : "heart")
                            .symbolEffect(.bounce, value: burst)
                            .contentTransition(.symbolEffect(.replace))
                        Text("\(store.likeCount(current))").monospacedDigit().contentTransition(.numericText())
                    }
                    .font(.ds(17, .semibold)).foregroundStyle(DS.accent)
                    .frame(width: 92, height: 56)
                    .background(DS.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(PressableStyle(scale: 0.92))
                .animation(DS.spring, value: store.likeCount(current))
                .accessibilityIdentifier("heart")

                PrimaryButton(title: "Play") { dismiss(); onPlay() }
            }
            .padding(.horizontal, 20)

            HStack(spacing: 18) {
                ForEach(MusicApp.allCases.filter { $0 != store.myApp }) { a in
                    Button { Haptic.tap(); openURL(current.url(for: a)) } label: {
                        Text(a.name).font(.ds(14, .medium)).foregroundStyle(DS.text3)
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.top, 16).padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity)
        .background(DS.bg)
    }
}

// MARK: - Name + emoji sheet (new group / new playlist)

struct NameSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: LocalizedStringKey
    let placeholder: LocalizedStringKey
    let emojis: [String]
    let onDone: (String, String) -> Void

    @State private var name = ""
    @State private var emoji = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text(title).font(.ds(26, .bold)).foregroundStyle(DS.text).padding(.top, 36)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(emojis, id: \.self) { e in
                        Button { Haptic.soft(); withAnimation(DS.spring) { emoji = e } } label: {
                            Text(e).font(.system(size: 26))
                                .frame(width: 54, height: 54)
                                .background(Circle().fill(emoji == e ? DS.accentSoft : DS.fill))
                                .overlay(Circle().stroke(emoji == e ? DS.accent : .clear, lineWidth: 2))
                        }
                        .buttonStyle(PressableStyle(scale: 0.9, dim: false))
                    }
                }
                .padding(.vertical, 2)
            }

            VStack(alignment: .leading, spacing: 8) {
                TextField(placeholder, text: $name)
                    .font(.ds(22, .semibold)).foregroundStyle(DS.text)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(done)
                    .accessibilityIdentifier("nameField")
                Rectangle().fill(focused ? DS.accent : DS.line).frame(height: focused ? 2 : 1)
            }
            .animation(DS.spring, value: focused)

            Spacer()
            PrimaryButton(title: "Create", enabled: !trimmed.isEmpty) { done() }
                .accessibilityIdentifier("createButton")
                .padding(.bottom, 8)
        }
        .padding(.horizontal, 24)
        .background(DS.bg)
        .presentationDetents([.height(380)])
        .presentationCornerRadius(28)
        .presentationDragIndicator(.visible)
        .onAppear { emoji = emojis.first ?? "🎵"; focused = true }
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
    private func done() {
        guard !trimmed.isEmpty else { return }
        Haptic.success()
        onDone(trimmed, emoji)
        dismiss()
    }
}

// MARK: - Invite

struct InviteSheet: View {
    @Environment(Store.self) private var store
    let space: Space
    @State private var url: URL?
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(DS.accentSoft).frame(width: 96, height: 96)
                Text(space.emoji).font(.system(size: 44))
            }
            .padding(.top, 40)

            Text("Invite to \(space.name)").font(.ds(24, .bold)).foregroundStyle(DS.text).padding(.top, 20)
            Text("Anyone with the link can join and\nedit every playlist here. Up to 8 people.")
                .font(.ds(15)).foregroundStyle(DS.text3).multilineTextAlignment(.center).lineSpacing(3)
                .padding(.top, 8)

            Spacer()

            Group {
                if let url {
                    ShareLink(item: Store.friendlyInvite(url), message: Text("Let’s make playlists together on Sharelist 💕")) {
                        Text("Send invite link").font(.ds(17, .semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(DS.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .simultaneousGesture(TapGesture().onEnded { Haptic.tap() })
                } else if let error {
                    Text(error).font(.ds(15)).foregroundStyle(DS.text3).frame(minHeight: 56)
                } else {
                    PrimaryButton(title: "Send invite link", loading: true) {}
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
        .background(DS.bg)
        .task {
            do { url = try await store.inviteURL(for: space) }
            catch { self.error = space.isOwner ? String(localized: "Couldn’t create a link. Check that iCloud is on.") + "\n(\(error.localizedDescription))"
                                               : String(localized: "Only the person who made this group can invite.") }
        }
    }
}
