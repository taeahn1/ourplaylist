import SwiftUI

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    private var languageName: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        return Locale.current.localizedString(forLanguageCode: code)?.capitalized ?? code
    }
    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return "\(v) (\(b))"
    }

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("Settings").font(.ds(26, .bold)).foregroundStyle(DS.text).padding(.top, 36)

                section("My nickname") {
                    VStack(spacing: 8) {
                        TextField("Your nickname", text: $store.myName)
                            .font(.ds(20, .semibold)).foregroundStyle(DS.text)
                            .submitLabel(.done)
                        Rectangle().fill(DS.line).frame(height: 1)
                    }
                }

                section("My character") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                        ForEach(Characters.all, id: \.self) { e in
                            Button { Haptic.soft(); withAnimation(DS.spring) { store.myEmoji = e } } label: {
                                Avatar(id: e, size: 44)
                                    .frame(maxWidth: .infinity, minHeight: 60)
                                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(store.myEmoji == e ? DS.accentSoft : DS.fill))
                                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(store.myEmoji == e ? DS.accent : .clear, lineWidth: 2))
                            }
                            .buttonStyle(PressableStyle(scale: 0.9, dim: false))
                        }
                    }
                }

                section("I listen with") {
                    VStack(spacing: 8) {
                        ForEach(MusicApp.allCases) { a in
                            Button { Haptic.soft(); withAnimation(DS.spring) { store.myApp = a } } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: a.symbol).font(.ds(15, .bold)).foregroundStyle(.white)
                                        .frame(width: 34, height: 34)
                                        .background(a.tint, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    Text(a.name).font(.ds(16, .semibold)).foregroundStyle(DS.text)
                                    Spacer()
                                    if store.myApp == a {
                                        Image(systemName: "checkmark").font(.ds(15, .bold)).foregroundStyle(DS.accent)
                                    }
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(store.myApp == a ? DS.accentSoft : DS.fill))
                            }
                            .buttonStyle(PressableStyle(scale: 0.98, dim: false))
                        }
                    }
                }

                section("App") {
                    VStack(spacing: 0) {
                        row("globe", "Language", detail: languageName) { openSettings() }
                        DS.line.frame(height: 0.5).padding(.leading, 52)
                        row("bell", "Notifications") { openSettings() }
                        DS.line.frame(height: 0.5).padding(.leading, 52)
                        row("hand.raised", "Privacy policy") { openURL(URL(string: "https://taeahn1.github.io/ourplaylist/#privacy")!) }
                        DS.line.frame(height: 0.5).padding(.leading, 52)
                        row("questionmark.circle", "Help & feedback") { openURL(URL(string: "https://github.com/taeahn1/ourplaylist/issues")!) }
                    }
                    .background(DS.fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Text("Language and notifications open in iOS Settings → Sharelist.")
                        .font(.ds(12)).foregroundStyle(DS.text3).padding(.top, 8).padding(.horizontal, 4)
                }

                HStack {
                    Spacer()
                    VStack(spacing: 6) {
                        Image("char_bunny").resizable().scaledToFit().frame(width: 34)
                        Text("Sharelist \(version)").font(.ds(12, .medium)).foregroundStyle(DS.text3)
                    }
                    Spacer()
                }
                .padding(.vertical, 12)
            }
            .padding(.horizontal, 24)
        }
        .background(DS.bg)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
    }

    private func openSettings() {
        Haptic.tap()
        if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) }
    }

    private func section<C: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.ds(14, .semibold)).foregroundStyle(DS.text3)
            content()
        }
    }

    private func row(_ icon: String, _ title: LocalizedStringKey, detail: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.ds(16, .semibold)).foregroundStyle(DS.text2).frame(width: 26)
                Text(title).font(.ds(16, .medium)).foregroundStyle(DS.text)
                Spacer()
                if let detail { Text(detail).font(.ds(15)).foregroundStyle(DS.text3) }
                Image(systemName: "chevron.right").font(.ds(13, .bold)).foregroundStyle(DS.line)
            }
            .padding(.horizontal, 14).frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}
