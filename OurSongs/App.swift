import SwiftUI
import CloudKit
import UIKit

@main
struct SharelistApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = Store.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .background(DS.bg.ignoresSafeArea())
                .environment(store)
                .tint(DS.accent)
                .preferredColorScheme(.light)
                .onChange(of: phase) { _, p in if p == .active { Task { await store.load() } } }
        }
    }
}

// Accepting iCloud share links requires a scene delegate.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: session.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let m = options.cloudKitShareMetadata { accept(m) }
    }
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        accept(metadata)
    }
    private func accept(_ m: CKShare.Metadata) {
        Task { @MainActor in
            Store.shared.onboarded = true
            await Store.shared.accept(m)
        }
    }
}

enum Route: Hashable {
    case space(String)
    case playlist(String)
}

struct RootView: View {
    @Environment(Store.self) private var store
    @State private var path: [Route] = []
    @State private var restored = false

    var body: some View {
        ZStack {
            if store.onboarded {
                NavigationStack(path: $path) {
                    HomeView(path: $path)
                        .navigationDestination(for: Route.self) { r in
                            switch r {
                            case .space(let id): SpaceView(spaceID: id, path: $path)
                            case .playlist(let id): PlaylistView(playlistID: id)
                            }
                        }
                }
                .transition(.opacity)
                .task { await store.load(); restorePath() }
            } else {
                OnboardingView { space, playlist in
                    path = [.space(space.id), .playlist(playlist.id)]
                    restored = true
                }
                .transition(.opacity)
            }
        }
        .animation(DS.spring, value: store.onboarded)
        .toast(Binding(get: { store.banner }, set: { store.banner = $0 }))
    }

    /// Couples usually have one space: skip home and land where they left off.
    private func restorePath() {
        guard !restored else { return }
        restored = true
        var p: [Route] = []
        if store.spaces.count == 1, let s = store.spaces.first { p.append(.space(s.id)) }
        if let last = store.lastPlaylistID, let pl = store.playlists.first(where: { $0.id == last }) {
            if p.isEmpty || store.spaces.first?.id != pl.spaceID { p = [.space(pl.spaceID)] }
            p.append(.playlist(pl.id))
        }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { path = p }
    }
}
