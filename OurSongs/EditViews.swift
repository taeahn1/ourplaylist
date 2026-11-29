import SwiftUI
import PhotosUI

// MARK: - Edit sheet (playlist or group): name, emoji, color, optional cover photo

struct EditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: LocalizedStringKey
    let emojis: [String]
    let allowPhoto: Bool
    let onSave: (_ name: String, _ emoji: String, _ color: String, _ cover: Data?) -> Void

    @State private var name: String
    @State private var emoji: String
    @State private var color: String
    @State private var coverURL: URL?
    @State private var newCover: Data?
    @State private var removed = false
    @State private var pick: PhotosPickerItem?

    init(title: LocalizedStringKey, name: String, emoji: String, color: String, coverURL: URL? = nil,
         emojis: [String], allowPhoto: Bool,
         onSave: @escaping (String, String, String, Data?) -> Void) {
        self.title = title; self.emojis = emojis; self.allowPhoto = allowPhoto; self.onSave = onSave
        _name = State(initialValue: name); _emoji = State(initialValue: emoji)
        _color = State(initialValue: color); _coverURL = State(initialValue: coverURL)
    }

    private var previewImage: UIImage? {
        if let newCover { return UIImage(data: newCover) }
        if !removed, let coverURL { return UIImage(contentsOfFile: coverURL.path) }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text(title).font(.ds(26, .bold)).foregroundStyle(DS.text).padding(.top, 36)

                HStack {
                    Spacer()
                    ZStack {
                        if let img = previewImage {
                            Image(uiImage: img).resizable().scaledToFill()
                        } else {
                            Palette.gradient(color)
                            Text(emoji).font(.system(size: 52))
                        }
                    }
                    .frame(width: 140, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .shadow(color: Color(hex: 0x8A5A44).opacity(0.18), radius: 18, y: 8)
                    .animation(DS.spring, value: color)
                    .animation(DS.spring, value: emoji)
                    Spacer()
                }

                if allowPhoto {
                    HStack(spacing: 10) {
                        PhotosPicker(selection: $pick, matching: .images) {
                            Label(previewImage == nil ? "Choose a photo" : "Change photo", systemImage: "photo")
                                .font(.ds(15, .semibold)).foregroundStyle(DS.accent)
                                .padding(.horizontal, 16).frame(height: 40)
                                .background(DS.accentSoft, in: Capsule())
                        }
                        if previewImage != nil {
                            Button { Haptic.tap(); newCover = nil; removed = true } label: {
                                Text("Remove photo").font(.ds(15, .medium)).foregroundStyle(DS.text3)
                                    .padding(.horizontal, 14).frame(height: 40)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .onChange(of: pick) { _, item in
                        Task {
                            if let d = try? await item?.loadTransferable(type: Data.self), let img = UIImage(data: d) {
                                newCover = Self.jpeg(img); removed = false
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Name").font(.ds(14, .medium)).foregroundStyle(DS.text3)
                    TextField("", text: $name).font(.ds(22, .semibold)).foregroundStyle(DS.text)
                        .accessibilityIdentifier("editName")
                    Rectangle().fill(DS.line).frame(height: 1)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Emoji").font(.ds(14, .medium)).foregroundStyle(DS.text3)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(emojis, id: \.self) { e in
                                Button { Haptic.soft(); withAnimation(DS.spring) { emoji = e } } label: {
                                    Text(e).font(.system(size: 26)).frame(width: 52, height: 52)
                                        .background(Circle().fill(emoji == e ? DS.accentSoft : DS.fill))
                                        .overlay(Circle().stroke(emoji == e ? DS.accent : .clear, lineWidth: 2))
                                }
                                .buttonStyle(PressableStyle(scale: 0.9, dim: false))
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Color").font(.ds(14, .medium)).foregroundStyle(DS.text3)
                    HStack(spacing: 12) {
                        ForEach(Palette.ids, id: \.self) { c in
                            Button { Haptic.soft(); withAnimation(DS.spring) { color = c } } label: {
                                Circle().fill(Palette.gradient(c)).frame(width: 34, height: 34)
                                    .overlay(Circle().stroke(.white, lineWidth: color == c ? 3 : 0).padding(2))
                                    .overlay(Circle().stroke(color == c ? DS.text : .clear, lineWidth: 1.5))
                                    .scaleEffect(color == c ? 1.12 : 1)
                            }
                            .buttonStyle(PressableStyle(scale: 0.88, dim: false))
                        }
                    }
                }

                PrimaryButton(title: "Save", enabled: !name.trimmingCharacters(in: .whitespaces).isEmpty) {
                    Haptic.success()
                    let cover: Data? = newCover ?? (removed ? Data() : nil)
                    onSave(name.trimmingCharacters(in: .whitespaces), emoji, color, cover)
                    dismiss()
                }
                .accessibilityIdentifier("saveEdit")
                .padding(.top, 6).padding(.bottom, 20)
            }
            .padding(.horizontal, 24)
        }
        .background(DS.bg)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
    }

    static func jpeg(_ img: UIImage) -> Data? {
        let side: CGFloat = 900
        let scale = min(1, side / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        return UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
            .jpegData(compressionQuality: 0.82)
    }
}

// MARK: - Import (a pasted/shared link: one song or a whole playlist)

struct ImportSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let playlist: Playlist
    let text: String
    let onDone: (String) -> Void

    @State private var outcome: LinkImport.Outcome?
    @State private var picked: Set<String> = []
    @State private var asNew = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch outcome {
            case nil:
                VStack(spacing: 14) {
                    ProgressView()
                    Text("Reading the link…").font(.ds(15)).foregroundStyle(DS.text3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let msg):
                VStack(spacing: 14) {
                    Text("🤔").font(.system(size: 48))
                    Text(msg).font(.ds(16, .medium)).foregroundStyle(DS.text2).multilineTextAlignment(.center)
                }
                .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .song(let s):
                single(s)
            case .playlist(let name, let list):
                many(name, list)
            }
        }
        .background(DS.bg)
        .task {
            let o = await LinkImport.resolve(text)
            if case .playlist(_, let l) = o { picked = Set(l.map(\.id)) }
            withAnimation(DS.spring) { outcome = o }
        }
    }

    private func single(_ s: Song) -> some View {
        VStack(spacing: 0) {
            Artwork(url: s.artworkURL, size: 180, radius: 24).padding(.top, 44)
            Text(s.title).font(.ds(22, .bold)).foregroundStyle(DS.text).padding(.top, 22).multilineTextAlignment(.center)
            Text(s.artist).font(.ds(16)).foregroundStyle(DS.text3).padding(.top, 4)
            Spacer()
            PrimaryButton(title: "Add to \(playlist.name)", enabled: !store.contains(s, in: playlist)) {
                Task { await store.add(s, to: playlist) }
                onDone(String(localized: "Added “\(s.title)”")); dismiss()
            }
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 24)
    }

    private func many(_ name: String, _ list: [Song]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(name).font(.ds(24, .bold)).foregroundStyle(DS.text)
                Text("\(list.count) songs found").font(.ds(15)).foregroundStyle(DS.text3)
                Picker("", selection: $asNew) {
                    Text("New playlist").tag(true)
                    Text("Add to \(playlist.name)").tag(false)
                }
                .pickerStyle(.segmented)
                .padding(.top, 12)
            }
            .padding(.horizontal, 24).padding(.top, 36).padding(.bottom, 16)
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(list) { s in
                        let on = picked.contains(s.id)
                        Button {
                            Haptic.soft()
                            if on { picked.remove(s.id) } else { picked.insert(s.id) }
                        } label: {
                            HStack(spacing: 12) {
                                Artwork(url: s.artworkURL, size: 44, radius: 10)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.title).font(.ds(15, .semibold)).foregroundStyle(DS.text).lineLimit(1)
                                    Text(s.artist).font(.ds(13)).foregroundStyle(DS.text3).lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22)).foregroundStyle(on ? DS.accent : DS.line)
                            }
                            .padding(.vertical, 6).contentShape(Rectangle())
                        }
                        .buttonStyle(RowPressStyle())
                    }
                }
                .padding(.horizontal, 20)
            }
            BottomCTA {
                PrimaryButton(title: "Add \(picked.count) songs", enabled: !picked.isEmpty) {
                    let make = asNew
                    let chosen = list.filter { picked.contains($0.id) && (make || !store.contains($0, in: playlist)) }
                    Task {
                        var target = playlist
                        if make, let sp = store.space(of: playlist) {
                            target = await store.createPlaylist(in: sp, name: name, emoji: "🎵")
                        }
                        for s in chosen.reversed() { await store.add(s, to: target, celebrate: false) }
                    }
                    onDone(make ? String(localized: "Created “\(name)” with \(chosen.count) songs") : String(localized: "Added \(chosen.count) songs"))
                    dismiss()
                }
            }
        }
    }
}

// MARK: - "Copy link to add" card shown when the clipboard looks like a music link

struct PasteCard: View {
    let onPaste: (String) -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "link").font(.ds(16, .bold)).foregroundStyle(DS.accent)
                .frame(width: 40, height: 40).background(DS.accentSoft, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("Music link copied").font(.ds(15, .semibold)).foregroundStyle(DS.text)
                Text("Add it to this playlist?").font(.ds(13)).foregroundStyle(DS.text3)
            }
            Spacer()
            PasteButton(payloadType: String.self) { items in
                if let t = items.first { onPaste(t) }
            }
            .labelStyle(.titleOnly)
            .buttonBorderShape(.capsule)
            .tint(DS.accent)
            Button(action: onClose) {
                Image(systemName: "xmark").font(.ds(12, .bold)).foregroundStyle(DS.text3).frame(width: 28, height: 28)
            }
        }
        .padding(14)
        .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color(hex: 0x8A5A44).opacity(0.12), radius: 16, y: 6)
        .padding(.horizontal, 16)
    }
}

// MARK: - Milestone celebration

struct Celebration: View {
    let count: Int
    @State private var pop = false
    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: -18) {
                Avatar(id: "🐰", size: 96).rotationEffect(.degrees(pop ? -10 : 0))
                Avatar(id: "🐻", size: 96).rotationEffect(.degrees(pop ? 10 : 0))
            }
            Text("\(count) songs together!").font(.ds(26, .bold)).foregroundStyle(DS.text)
            Text("Your playlist keeps growing 💕").font(.ds(16)).foregroundStyle(DS.text3)
        }
        .padding(36)
        .background(.white, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 30, y: 12)
        .overlay(alignment: .top) {
            HStack(spacing: 26) {
                ForEach(0..<5, id: \.self) { i in
                    Image(systemName: "heart.fill").foregroundStyle(DS.accent.opacity(0.8))
                        .font(.system(size: CGFloat(12 + i * 3)))
                        .offset(y: pop ? -40 - CGFloat(i % 2) * 18 : 10).opacity(pop ? 1 : 0)
                }
            }
        }
        .scaleEffect(pop ? 1 : 0.6).opacity(pop ? 1 : 0)
        .onAppear { Haptic.success(); withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { pop = true } }
    }
}
