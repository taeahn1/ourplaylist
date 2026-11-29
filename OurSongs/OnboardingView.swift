import SwiftUI

/// Welcome → which app do you listen with → pick your emoji → who is this for.
struct OnboardingView: View {
    @Environment(Store.self) private var store
    let onFinish: (Space, Playlist) -> Void

    @State private var step = 0
    @State private var app: MusicApp = .apple
    @State private var emoji = "🐰"
    @State private var name = ""
    @FocusState private var nameFocused: Bool
    @State private var kind = 0
    @State private var busy = false
    @State private var appear = false

    private let emojis = Characters.all
    private let kinds: [(emoji: String, title: LocalizedStringKey, sub: LocalizedStringKey, name: String)] = [
        ("💕", "My partner", "A playlist just for the two of you", "Us"),
        ("👯", "Friends or family", "Up to 8 people, as many playlists as you like", "Friends"),
        ("🎧", "Just me for now", "You can invite people anytime", "Mine"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBar
            ScrollView {
                ZStack(alignment: .topLeading) {
                    switch step {
                    case 0: welcome.transition(.opacity)
                    case 1: appStep.transition(.push(from: .trailing))
                    case 2: emojiStep.transition(.push(from: .trailing))
                    default: kindStep.transition(.push(from: .trailing))
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
            BottomCTA {
                PrimaryButton(title: step == 0 ? "Get started" : step == 3 ? "Start" : "Next",
                              enabled: step != 2 || !name.trimmingCharacters(in: .whitespaces).isEmpty, loading: busy) { next() }
                    .accessibilityIdentifier("onboardingNext")
            }
        }
        .background(DS.bg)
        .onAppear { withAnimation(DS.spring.delay(0.1)) { appear = true } }
    }

    private var topBar: some View {
        HStack {
            if step > 0 {
                Button { withAnimation(DS.spring) { step -= 1 } } label: {
                    Image(systemName: "chevron.left").font(.ds(20, .semibold)).foregroundStyle(DS.text)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(PressableStyle(scale: 0.9))
                Spacer()
                HStack(spacing: 6) {
                    ForEach(1...3, id: \.self) { i in
                        Capsule().fill(i <= step ? DS.accent : DS.line)
                            .frame(width: i == step ? 18 : 6, height: 6)
                    }
                }
                .animation(DS.spring, value: step)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .frame(height: 44)
        .padding(.horizontal, 8)
    }

    private func next() {
        Haptic.tap()
        if step < 3 { withAnimation(DS.spring) { step += 1 }; return }
        busy = true
        Task {
            store.myApp = app
            store.myEmoji = emoji
            store.myName = name.trimmingCharacters(in: .whitespaces)
            let k = kinds[kind]
            let space = await store.createSpace(name: String(localized: String.LocalizationValue(k.name)), emoji: k.emoji)
            let firstName = kind == 0 ? String(localized: "Our songs") : kind == 1 ? String(localized: "Shared mix") : String(localized: "Favorites")
            let playlist = await store.createPlaylist(in: space, name: firstName, emoji: "🎵")
            Haptic.success()
            store.lastPlaylistID = playlist.id
            onFinish(space, playlist)
            Store.requestNotificationPermission()
            store.onboarded = true
            busy = false
        }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer().frame(height: 60)
            ZStack {
                Circle().fill(DS.accentSoft).frame(width: 230, height: 230)
                    .scaleEffect(appear ? 1 : 0.6)
                Avatar(id: "🐰", size: 120)
                    .rotationEffect(.degrees(appear ? -8 : 0))
                    .offset(x: appear ? -52 : 0, y: appear ? 6 : 30)
                Avatar(id: "🐻", size: 120)
                    .rotationEffect(.degrees(appear ? 8 : 0))
                    .offset(x: appear ? 52 : 0, y: appear ? 6 : 30)
                Image(systemName: "heart.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(DS.accent)
                    .offset(y: appear ? -86 : -40)
                    .scaleEffect(appear ? 1 : 0.2)
                    .shadow(color: DS.accent.opacity(0.35), radius: 10, y: 4)
            }
            .frame(height: 260)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 64)
            .opacity(appear ? 1 : 0)

            Text("Make playlists\ntogether.")
                .font(.ds(34, .bold)).foregroundStyle(DS.text).lineSpacing(2)
            Text("Everyone keeps their own music app.\nYou share the playlist.")
                .font(.ds(17)).foregroundStyle(DS.text3).lineSpacing(3)
                .padding(.top, 12)
        }
        .opacity(appear ? 1 : 0)
        .offset(y: appear ? 0 : 12)
    }

    private var appStep: some View {
        VStack(alignment: .leading, spacing: 32) {
            header("Which app do you\nlisten with?", "Songs will open right in this app")
            VStack(spacing: 10) {
                ForEach(MusicApp.allCases) { a in
                    choiceRow(selected: app == a, id: "app-\(a.rawValue)") {
                        app = a
                    } content: {
                        Image(systemName: a.symbol).font(.ds(18, .bold)).foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(a.tint, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        Text(a.name).font(.ds(17, .semibold)).foregroundStyle(DS.text)
                    }
                }
            }
        }
    }

    private var emojiStep: some View {
        VStack(alignment: .leading, spacing: 32) {
            header("Who are you?", "Your name and character show next to the songs you add")
            VStack(alignment: .leading, spacing: 8) {
                TextField("Your nickname", text: $name)
                    .font(.ds(22, .semibold)).foregroundStyle(DS.text)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onSubmit { nameFocused = false }
                    .accessibilityIdentifier("nicknameField")
                Rectangle().fill(nameFocused ? DS.accent : DS.line).frame(height: nameFocused ? 2 : 1)
            }
            .animation(DS.spring, value: nameFocused)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(emojis, id: \.self) { e in
                    Button {
                        Haptic.soft()
                        withAnimation(DS.spring) { emoji = e }
                    } label: {
                        Avatar(id: e, size: 64)
                            .frame(maxWidth: .infinity, minHeight: 92)
                            .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(emoji == e ? DS.accentSoft : DS.fill))
                            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(emoji == e ? DS.accent : .clear, lineWidth: 2))
                            .scaleEffect(emoji == e ? 1.04 : 1)
                    }
                    .buttonStyle(PressableStyle(scale: 0.92, dim: false))
                    .accessibilityIdentifier("emoji-\(e)")
                }
            }
        }
    }

    private var kindStep: some View {
        VStack(alignment: .leading, spacing: 32) {
            header("Who’s it for?", "You can make more groups later")
            VStack(spacing: 10) {
                ForEach(kinds.indices, id: \.self) { i in
                    choiceRow(selected: kind == i, id: "kind-\(i)") { kind = i } content: {
                        Text(kinds[i].emoji).font(.system(size: 28)).frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(kinds[i].title).font(.ds(17, .semibold)).foregroundStyle(DS.text)
                            Text(kinds[i].sub).font(.ds(14)).foregroundStyle(DS.text3)
                        }
                    }
                }
            }
        }
    }

    // MARK: Pieces

    private func header(_ title: LocalizedStringKey, _ sub: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.ds(28, .bold)).foregroundStyle(DS.text).lineSpacing(2)
            Text(sub).font(.ds(17)).foregroundStyle(DS.text3)
        }
    }

    private func choiceRow<C: View>(selected: Bool, id: String, action: @escaping () -> Void,
                                    @ViewBuilder content: () -> C) -> some View {
        Button {
            Haptic.soft()
            withAnimation(DS.spring) { action() }
        } label: {
            HStack(spacing: 14) {
                content()
                Spacer()
                ZStack {
                    Circle().stroke(selected ? DS.accent : DS.line, lineWidth: 2).frame(width: 24, height: 24)
                    if selected {
                        Circle().fill(DS.accent).frame(width: 24, height: 24)
                            .overlay(Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white))
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(selected ? DS.accentSoft : DS.fill))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(selected ? DS.accent.opacity(0.5) : .clear, lineWidth: 1.5))
        }
        .buttonStyle(PressableStyle(scale: 0.98, dim: false))
        .accessibilityIdentifier(id)
    }
}
