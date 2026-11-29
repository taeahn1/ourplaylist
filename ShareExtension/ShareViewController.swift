import UIKit
import SwiftUI
import CloudKit
import UniformTypeIdentifiers

/// Share sheet → Sharelist: pick a playlist, add a note, done. Writes directly to iCloud.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let host = UIHostingController(rootView: ShareRoot(
            loadText: { [weak self] in await self?.sharedText() ?? "" },
            close: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        ))
        host.view.backgroundColor = UIColor(DS.bg)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    /// First URL (or text containing one) from the share payload.
    func sharedText() async -> String {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let u = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL { return u.absoluteString }
        }
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            if let t = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String { return t }
        }
        return ""
    }
}

struct ShareRoot: View {
    let loadText: () async -> String
    let close: () -> Void

    @State private var snap = Snapshot.load()
    @State private var outcome: LinkImport.Outcome?
    @State private var picked: Snapshot.Item?
    @State private var newInSpace: Snapshot.Item?   // non-nil → create a new playlist in this item's group
    @State private var note = ""
    @State private var saving = false
    @State private var done = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel", action: close).font(.ds(16, .medium)).foregroundStyle(DS.text3)
                Spacer()
                Text("Sharelist").font(.ds(17, .bold)).foregroundStyle(DS.text)
                Spacer()
                Color.clear.frame(width: 56)
            }
            .padding(.horizontal, 20).frame(height: 56)

            if done {
                VStack(spacing: 14) {
                    Avatar(id: snap?.myEmoji ?? "🐰", size: 90)
                    Text("Added 💕").font(.ds(22, .bold)).foregroundStyle(DS.text)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.scale.combined(with: .opacity))
            } else if snap == nil || snap?.playlists.isEmpty == true {
                message("Open Sharelist once to set up your playlists.")
            } else {
                switch outcome {
                case nil:
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let m):
                    message(m)
                case .song(let s):
                    form(songs: [s], title: s.title, subtitle: s.artist, art: s.artworkURL)
                case .playlist(let name, let list):
                    form(songs: list, title: name, subtitle: String(localized: "\(list.count) songs"), art: list.first?.artworkURL)
                }
            }
        }
        .background(DS.bg)
        .task {
            let text = await loadText()
            let o = await LinkImport.resolve(text)
            picked = snap?.playlists.first { $0.id == snap?.lastPlaylistID } ?? snap?.playlists.first
            if case .playlist = o { newInSpace = groups.first; picked = nil }
            withAnimation(DS.spring) { outcome = o }
        }
    }

    private func message(_ m: String) -> some View {
        VStack(spacing: 12) {
            Text("🤔").font(.system(size: 44))
            Text(m).font(.ds(16, .medium)).foregroundStyle(DS.text2).multilineTextAlignment(.center)
            Button("Close", action: close).font(.ds(16, .semibold)).foregroundStyle(DS.accent).padding(.top, 8)
        }
        .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func form(songs: [Song], title: String, subtitle: String, art: URL?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    Artwork(url: art, size: 72, radius: 16)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.ds(18, .bold)).foregroundStyle(DS.text).lineLimit(2)
                        Text(subtitle).font(.ds(14)).foregroundStyle(DS.text3).lineLimit(1)
                    }
                }
                .padding(.top, 8)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Add to").font(.ds(14, .semibold)).foregroundStyle(DS.text3)
                    if songs.count > 1 {
                        ForEach(groups) { g in
                            Button { Haptic.soft(); withAnimation(DS.spring) { newInSpace = g; picked = nil } } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "sparkles").font(.ds(18, .bold)).foregroundStyle(DS.accent)
                                        .frame(width: 42, height: 42)
                                        .background(DS.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("New playlist “\(title)”").font(.ds(16, .semibold)).foregroundStyle(DS.text).lineLimit(1)
                                        Text("\(g.spaceEmoji) \(g.spaceName)").font(.ds(13)).foregroundStyle(DS.text3)
                                    }
                                    Spacer()
                                    Image(systemName: newInSpace?.zoneName == g.zoneName ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 22)).foregroundStyle(newInSpace?.zoneName == g.zoneName ? DS.accent : DS.line)
                                }
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(newInSpace?.zoneName == g.zoneName ? DS.accentSoft : DS.fill))
                            }
                            .buttonStyle(PressableStyle(scale: 0.98, dim: false))
                        }
                    }
                    ForEach(snap?.playlists ?? []) { p in
                        Button { Haptic.soft(); withAnimation(DS.spring) { picked = p; newInSpace = nil } } label: {
                            HStack(spacing: 12) {
                                Text(p.emoji).font(.system(size: 22)).frame(width: 42, height: 42)
                                    .background(Palette.gradient(p.color), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).font(.ds(16, .semibold)).foregroundStyle(DS.text)
                                    Text("\(p.spaceEmoji) \(p.spaceName)").font(.ds(13)).foregroundStyle(DS.text3)
                                }
                                Spacer()
                                Image(systemName: picked?.id == p.id ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22)).foregroundStyle(picked?.id == p.id ? DS.accent : DS.line)
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(picked?.id == p.id ? DS.accentSoft : DS.fill))
                        }
                        .buttonStyle(PressableStyle(scale: 0.98, dim: false))
                    }
                }

                if songs.count == 1 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("A little note (optional)").font(.ds(14, .semibold)).foregroundStyle(DS.text3)
                        TextField("e.g. reminds me of you", text: $note).font(.ds(17, .medium)).foregroundStyle(DS.text)
                        Rectangle().fill(DS.line).frame(height: 1)
                    }
                }

                PrimaryButton(title: songs.count == 1 ? "Add" : "Add \(songs.count) songs",
                              enabled: picked != nil || newInSpace != nil, loading: saving) {
                    Task { await save(songs, newName: title) }
                }
                .padding(.top, 4).padding(.bottom, 20)
            }
            .padding(.horizontal, 20)
        }
    }

    /// One entry per group (for "New playlist in …").
    private var groups: [Snapshot.Item] {
        var seen = Set<String>(), out: [Snapshot.Item] = []
        for p in snap?.playlists ?? [] where !seen.contains(p.zoneName) { seen.insert(p.zoneName); out.append(p) }
        return out
    }

    private func save(_ songs: [Song], newName: String) async {
        guard let base = newInSpace ?? picked, let snap else { return }
        saving = true
        let container = CKContainer(identifier: "iCloud.io.github.taeahn1.sharelist.data")
        let db = base.isOwner ? container.privateCloudDatabase : container.sharedCloudDatabase
        let zone = CKRecordZone.ID(zoneName: base.zoneName, ownerName: base.ownerName)
        var records: [CKRecord] = []
        var p = base
        if newInSpace != nil {
            let pid = UUID().uuidString
            let r = CKRecord(recordType: "Playlist", recordID: .init(recordName: pid, zoneID: zone))
            r["name"] = newName; r["emoji"] = "🎵"; r["color"] = "coral"; r["createdAt"] = Date()
            records.append(r)
            p.id = pid
        }
        let basePos = -Date().timeIntervalSince1970
        for (i, s) in songs.enumerated() {
            var vid = s.youtubeVideoID
            if vid == nil, songs.count <= 5 { vid = await YouTubeLookup.videoID(title: s.title, artist: s.artist) }
            let r = CKRecord(recordType: "Song", recordID: .init(recordName: UUID().uuidString, zoneID: zone))
            r["playlist"] = p.id; r["title"] = s.title; r["artist"] = s.artist
            r["artworkURL"] = s.artworkURL?.absoluteString; r["appleMusicID"] = s.appleMusicID
            r["youtubeVideoID"] = vid; r["addedBy"] = snap.myEmoji; r["addedByID"] = snap.myID
            r["note"] = songs.count == 1 ? note.trimmingCharacters(in: .whitespaces) : ""
            r["addedAt"] = Date(); r["hearts"] = 0; r["position"] = basePos + Double(i) / 1000
            records.append(r)
        }
        _ = try? await db.modifyRecords(saving: records, deleting: [])
        Haptic.success()
        withAnimation(DS.spring) { done = true }
        try? await Task.sleep(for: .seconds(0.9))
        close()
    }
}
