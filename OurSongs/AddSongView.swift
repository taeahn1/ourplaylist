import SwiftUI

struct AddSongView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let playlist: Playlist
    let onAdded: (Song) -> Void

    @State private var query = ""
    @State private var results: [Song] = []
    @State private var loading = false
    @State private var picked: Song?
    @State private var note = ""
    @FocusState private var focused: Bool
    @State private var importText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let picked {
                noteStep(picked).transition(.push(from: .trailing))
            } else {
                searchStep.transition(.push(from: .leading))
            }
        }
        .animation(DS.spring, value: picked)
        .sheet(item: Binding(get: { importText.map { ImportText(text: $0) } }, set: { importText = $0?.text })) { it in
            ImportSheet(playlist: playlist, text: it.text) { msg in onAdded(Song(title: msg, artist: "")); dismiss() }
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(28)
        }
        .background(DS.bg)
        .onAppear { focused = true }
    }

    // MARK: Search

    private var searchStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What should\nwe add?")
                .font(.ds(26, .bold)).foregroundStyle(DS.text).lineSpacing(4)
                .padding(.horizontal, 24).padding(.top, 32).padding(.bottom, 20)

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.ds(17, .semibold)).foregroundStyle(DS.text3)
                TextField("Songs, artists", text: $query)
                    .font(.ds(17)).foregroundStyle(DS.text)
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("searchField")
                if !query.isEmpty {
                    Button { query = ""; results = [] } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(DS.text3)
                    }
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(DS.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 20)
            .animation(DS.spring, value: query.isEmpty)

            HStack(spacing: 8) {
                Image(systemName: "link").font(.ds(13, .bold)).foregroundStyle(DS.text3)
                Text("Have a link from a music app?").font(.ds(14)).foregroundStyle(DS.text3)
                Spacer()
                PasteButton(payloadType: String.self) { items in
                    if let t = items.first { importText = t }
                }
                .labelStyle(.titleOnly)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .tint(DS.accent)
            }
            .padding(.horizontal, 24).padding(.top, 12)
            .opacity(query.isEmpty ? 1 : 0)
            .frame(height: query.isEmpty ? nil : 0)

            ScrollView {
                LazyVStack(spacing: 2) {
                    if loading && results.isEmpty {
                        ForEach(0..<6, id: \.self) { _ in SkeletonRow() }
                    }
                    ForEach(Array(results.enumerated()), id: \.element.id) { i, song in
                        let already = store.contains(song, in: playlist)
                        Button {
                            guard !already else { Haptic.error(); return }
                            Haptic.tap()
                            focused = false
                            picked = song
                        } label: {
                            HStack(spacing: 14) {
                                Artwork(url: song.artworkURL, size: 48, radius: 10)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(song.title).font(.ds(16, .semibold)).foregroundStyle(DS.text).lineLimit(1)
                                    Text(song.artist).font(.ds(14)).foregroundStyle(DS.text3).lineLimit(1)
                                }
                                Spacer()
                                if already {
                                    Text("Added").font(.ds(13, .semibold)).foregroundStyle(DS.text3)
                                } else {
                                    Image(systemName: "plus").font(.ds(15, .bold)).foregroundStyle(DS.accent)
                                        .frame(width: 32, height: 32)
                                        .background(DS.accentSoft, in: Circle())
                                }
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RowPressStyle())
                        .transition(.opacity.combined(with: .offset(y: 8)))
                        .animation(DS.spring.delay(Double(min(i, 10)) * 0.02), value: results)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard q.count >= 1 else { results = []; return }
            try? await Task.sleep(for: .milliseconds(280)) // debounce
            guard !Task.isCancelled else { return }
            loading = true
            let r = (try? await SearchService.search(q)) ?? []
            guard !Task.isCancelled else { return }
            withAnimation(DS.spring) { results = r }
            loading = false
        }
    }

    // MARK: Note

    private func noteStep(_ song: Song) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(DS.spring) { picked = nil; note = "" } } label: {
                Image(systemName: "chevron.left").font(.ds(20, .semibold)).foregroundStyle(DS.text)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(PressableStyle(scale: 0.9))
            .padding(.leading, 8).padding(.top, 12)

            VStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 16) {
                    Artwork(url: song.artworkURL, size: 72, radius: 16)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(song.title).font(.ds(19, .bold)).foregroundStyle(DS.text).lineLimit(2)
                        Text(song.artist).font(.ds(15)).foregroundStyle(DS.text3)
                    }
                }
                Text("Leave a\nlittle note?")
                    .font(.ds(26, .bold)).foregroundStyle(DS.text).lineSpacing(4)
                VStack(alignment: .leading, spacing: 8) {
                    TextField("e.g. reminds me of you", text: $note)
                        .font(.ds(20, .medium)).foregroundStyle(DS.text)
                        .accessibilityIdentifier("noteField")
                    Rectangle().fill(DS.line).frame(height: 1)
                }
            }
            .padding(.horizontal, 24).padding(.top, 16)

            Spacer()

            BottomCTA {
                PrimaryButton(title: note.isEmpty ? "Add without a note" : "Add") {
                    var s = song
                    s.note = note.trimmingCharacters(in: .whitespaces)
                    Haptic.success()
                    Task { await store.add(s, to: playlist) }
                    onAdded(s)
                    dismiss()
                }
                .accessibilityIdentifier("confirmAdd")
            }
        }
    }
}

private struct SkeletonRow: View {
    @State private var on = false
    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DS.fill).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(DS.fill).frame(width: 150, height: 12)
                Capsule().fill(DS.fill).frame(width: 90, height: 10)
            }
            Spacer()
        }
        .padding(.vertical, 8)
        .opacity(on ? 0.5 : 1)
        .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { on = true } }
    }
}
