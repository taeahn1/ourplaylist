import SwiftUI
import CloudKit
import UIKit
import UserNotifications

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
                .environment(Player.shared)
                .tint(DS.accent)
                .preferredColorScheme(.light)
                .onChange(of: phase) { _, p in if p == .active { Task { await store.refreshIfStale() } } }
                .onOpenURL { url in Task { await store.handle(url) } }
        }
    }
}

// Accepting iCloud share links requires a scene delegate.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        application.registerForRemoteNotifications()
        return true
    }

    /// CloudKit silent push: something changed in a shared group → reload and announce.
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        await Store.shared.load()
        return .newData
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if let pid = response.notification.request.content.userInfo["playlist"] as? String {
            await MainActor.run { Store.shared.openPlaylistID = pid }
        }
    }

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
                .task { await store.load(); restorePath(); await store.setupSubscriptions() }
                .onChange(of: store.openPlaylistID) { _, pid in
                    guard let pid, let pl = store.playlists.first(where: { $0.id == pid }) else { return }
                    path = [.space(pl.spaceID), .playlist(pl.id)]
                    store.openPlaylistID = nil
                }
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

    /// Always open on Home — it's the real main screen now.
    private func restorePath() { restored = true
    }
}
