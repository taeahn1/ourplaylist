import SwiftUI

@main
struct OurSongsApp: App {
    @State private var store = SongStore()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .tint(DS.accent)
                .preferredColorScheme(.light)
        }
    }
}

struct RootView: View {
    @Environment(SongStore.self) private var store
    var body: some View {
        ZStack {
            if store.roomCode.isEmpty {
                OnboardingView().transition(.opacity)
            } else {
                PlaylistView().transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            }
        }
        .animation(DS.spring, value: store.roomCode.isEmpty)
    }
}
