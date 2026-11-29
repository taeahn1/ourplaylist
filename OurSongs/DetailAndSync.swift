import SwiftUI

struct SongDetailView: View {
    @Environment(SongStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    let song: Song
    @State private var heartBurst = false

    private var current: Song { store.songs.first { $0.id == song.id } ?? song }

    var body: some View {
        VStack(spacing: 0) {
            Artwork(url: current.artworkURL, size: 200, radius: 24)
                .shadow(color: .black.opacity(0.12), radius: 24, y: 12)
                .padding(.top, 40)

            VStack(spacing: 6) {
                Text(current.title).font(.ds(22, .bold)).foregroundStyle(DS.text).multilineTextAlignment(.center)
                Text(current.artist).font(.ds(16)).foregroundStyle(DS.text3)
            }
            .padding(.top, 24).padding(.horizontal, 24)

            if !current.note.isEmpty {
                Text("\(current.addedBy)  \(current.note)")
                    .font(.ds(15, .medium)).foregroundStyle(DS.text2)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(DS.fill, in: Capsule())
                    .padding(.top, 14)
            }

            Spacer(minLength: 16)

            HStack(spacing: 10) {
                Button {
                    Haptic.soft()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { heartBurst = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { heartBurst = false }
                    Task { await store.toggleHeart(current) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "heart.fill").scaleEffect(heartBurst ? 1.35 : 1)
                        Text("\(current.hearts)").monospacedDigit().contentTransition(.numericText())
                    }
                    .font(.ds(16, .semibold)).foregroundStyle(DS.accent)
                    .frame(width: 84, height: 52)
                    .background(DS.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(PressableStyle(scale: 0.93))
                .animation(DS.spring, value: current.hearts)

                SecondaryButton(title: "YouTube Music", systemImage: "play.fill") { openURL(current.youtubeMusicURL) }
            }
            .padding(.horizontal, 20)

            PrimaryButton(title: "Apple Music에서 듣기", enabled: current.appleMusicURL != nil) {
                if let u = current.appleMusicURL { openURL(u) }
            }
            .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 8)
        }
        .background(DS.bg)
    }
}

struct SyncSheet: View {
    @Environment(SongStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let onDone: (String) -> Void
    @State private var syncing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("내 앱에 동기화").font(.ds(24, .bold)).foregroundStyle(DS.text)
                Text("우리 노래를 내 음악 앱 플레이리스트에 담아요")
                    .font(.ds(16)).foregroundStyle(DS.text3)
            }
            .padding(.horizontal, 24).padding(.top, 36).padding(.bottom, 24)

            VStack(spacing: 4) {
                syncRow(icon: "applelogo", title: "Apple Music", subtitle: "‘우리 노래’ 플레이리스트에 담기", loading: syncing) {
                    syncing = true
                    Task {
                        do {
                            let n = try await AppleMusicSync.sync(store.songs)
                            Haptic.success()
                            onDone(n == 0 ? "이미 모두 담겨 있어요" : "\(n)곡을 Apple Music에 담았어요")
                            dismiss()
                        } catch {
                            Haptic.error()
                            onDone(error.localizedDescription)
                        }
                        syncing = false
                    }
                }
                syncRow(icon: "play.rectangle.fill", title: "YouTube Music", subtitle: "곧 지원돼요", loading: false, disabled: true) {}
            }
            .padding(.horizontal, 20)

            Spacer()

            Button { store.leaveRoom(); dismiss() } label: {
                Text("코드 바꾸기").font(.ds(15, .medium)).foregroundStyle(DS.text3)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(PressableStyle())
            .padding(.bottom, 8)
        }
        .background(DS.bg)
    }

    private func syncRow(icon: String, title: String, subtitle: String, loading: Bool, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button { guard !disabled, !loading else { return }; Haptic.tap(); action() } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.ds(20, .semibold)).foregroundStyle(DS.text)
                    .frame(width: 48, height: 48)
                    .background(DS.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.ds(16, .semibold)).foregroundStyle(DS.text)
                    Text(subtitle).font(.ds(14)).foregroundStyle(DS.text3)
                }
                Spacer()
                if loading { ProgressView() }
                else { Image(systemName: "chevron.right").font(.ds(14, .semibold)).foregroundStyle(DS.line) }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .opacity(disabled ? 0.45 : 1)
        }
        .buttonStyle(RowPressStyle())
    }
}
