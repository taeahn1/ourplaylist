import SwiftUI
import UIKit

// MARK: - Tokens (Toss-like)

enum DS {
    // Warm palette: coral accent on warm whites
    static let accent = Color(hex: 0xF26B5B)
    static let accentSoft = Color(hex: 0xFFEFEA)
    static let text = Color(hex: 0x2B2421)
    static let text2 = Color(hex: 0x6B5E57)
    static let text3 = Color(hex: 0xA89C94)
    static let line = Color(hex: 0xEFE6E0)
    static let fill = Color(hex: 0xF7F1EC)
    static let bg = Color(hex: 0xFFFCFA)
    static let pink = Color(hex: 0xF04452)

    static let spring = Animation.spring(response: 0.38, dampingFraction: 0.82)
    static let pressSpring = Animation.spring(response: 0.25, dampingFraction: 0.7)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension Font {
    static func ds(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

// MARK: - Haptics

enum Haptic {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

// MARK: - Press effect

struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    var dim: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(dim && configuration.isPressed ? 0.85 : 1)
            .animation(DS.pressSpring, value: configuration.isPressed)
    }
}

/// Row press: subtle background highlight instead of scaling the whole row.
struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(configuration.isPressed ? DS.fill : .clear)
                    .padding(.horizontal, -8)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(DS.pressSpring, value: configuration.isPressed)
    }
}

// MARK: - Components

struct PrimaryButton: View {
    let title: LocalizedStringKey
    var enabled: Bool = true
    var loading: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            guard enabled, !loading else { return }
            Haptic.tap()
            action()
        } label: {
            ZStack {
                if loading { ProgressView().tint(.white) }
                else { Text(title).font(.ds(17, .semibold)) }
            }
            .foregroundStyle(enabled ? .white : DS.text3)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(enabled ? DS.accent : DS.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .animation(DS.spring, value: enabled)
    }
}

struct SecondaryButton: View {
    let title: LocalizedStringKey
    var systemImage: String? = nil
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage).font(.ds(15, .semibold)) }
                Text(title).font(.ds(16, .semibold))
            }
            .foregroundStyle(DS.accent)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(DS.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressableStyle())
    }
}

/// Bottom CTA area that fades the content behind it, Toss-style.
struct BottomCTA<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [DS.bg.opacity(0), DS.bg], startPoint: .top, endPoint: .bottom)
                .frame(height: 24)
            content
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .background(DS.bg)
        }
    }
}

struct Artwork: View {
    let url: URL?
    var size: CGFloat = 52
    var radius: CGFloat = 12
    var body: some View {
        ZStack {
            DS.fill
            Image(systemName: "music.note").font(.system(size: size * 0.36, weight: .semibold)).foregroundStyle(DS.text3)
            if let url { RemoteImage(url: url) }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(.black.opacity(0.04), lineWidth: 1))
    }
}

struct Toast: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.ds(15, .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 13)
            .background(Color(hex: 0x3A302B).opacity(0.96), in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
    }
}

extension View {
    func toast(_ text: Binding<String?>) -> some View {
        overlay(alignment: .top) {
            if let t = text.wrappedValue {
                Toast(text: t)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: t) {
                        try? await Task.sleep(for: .seconds(2))
                        withAnimation(DS.spring) { text.wrappedValue = nil }
                    }
            }
        }
        .animation(DS.spring, value: text.wrappedValue)
    }
}

// Keep the swipe-back gesture even though we hide the navigation bar.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }
    public func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { viewControllers.count > 1 }
}

// MARK: - Character avatars (emoji stays the stored id; we render the matching character art)

enum Characters {
    static let map: [String: String] = [
        "🐰": "char_bunny", "🐻": "char_bear", "🐱": "char_cat",
        "🐶": "char_puppy", "🦊": "char_fox", "🐥": "char_chick",
        "🐼": "char_panda", "🐨": "char_koala", "🦄": "char_unicorn",
    ]
    static let all = ["🐰", "🐻", "🐱", "🐶", "🦊", "🐥", "🐼", "🐨", "🦄"]
}

struct Avatar: View {
    let id: String
    var size: CGFloat = 24
    var body: some View {
        if let name = Characters.map[id] {
            Image(name).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size)
        } else {
            Text(id).font(.system(size: size * 0.8)).frame(width: size, height: size)
        }
    }
}

// MARK: - Cover palettes

enum Palette {
    static let ids = ["coral", "peach", "rose", "lilac", "sky", "mint", "sand", "night"]
    static func colors(_ id: String) -> [Color] {
        switch id {
        case "peach": [Color(hex: 0xFFE3C7), Color(hex: 0xFFB98A)]
        case "rose":  [Color(hex: 0xFFD3E0), Color(hex: 0xF58FB0)]
        case "lilac": [Color(hex: 0xE7DDFF), Color(hex: 0xB59CF2)]
        case "sky":   [Color(hex: 0xD6ECFF), Color(hex: 0x8DBFF2)]
        case "mint":  [Color(hex: 0xD9F5E6), Color(hex: 0x86D3AE)]
        case "sand":  [Color(hex: 0xF4ECDF), Color(hex: 0xD8C3A2)]
        case "night": [Color(hex: 0x4B4A6B), Color(hex: 0x23223A)]
        default:      [Color(hex: 0xFFD6C7), Color(hex: 0xFFB3A7)]
        }
    }
    static func gradient(_ id: String) -> LinearGradient {
        LinearGradient(colors: colors(id), startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Cached network image with retries; transparent (shows the layer below) until it loads.
struct RemoteImage: View {
    let url: URL
    @State private var img: UIImage?
    var body: some View {
        ZStack { if let img { Image(uiImage: img).resizable().scaledToFill().transition(.opacity) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: url) {
                if let c = ImageCache.remote(url) { img = c; return }
                for attempt in 0..<4 {
                    if let (d, _) = try? await URLSession.shared.data(from: url), let i = UIImage(data: d)?.preparingForDisplay() {
                        ImageCache.storeRemote(i, url)
                        withAnimation(.easeOut(duration: 0.2)) { img = i }
                        return
                    }
                    if Task.isCancelled { return }
                    try? await Task.sleep(for: .seconds(Double(attempt + 1)))
                }
            }
    }
}

enum ImageCache {
    private static let cache = NSCache<NSString, UIImage>()
    static func forget(_ url: URL) { cache.removeObject(forKey: url.path as NSString) }
    static func remote(_ url: URL) -> UIImage? { cache.object(forKey: url.absoluteString as NSString) }
    static func storeRemote(_ i: UIImage, _ url: URL) { cache.setObject(i, forKey: url.absoluteString as NSString) }
    static func load(_ url: URL) -> UIImage? {
        if let i = cache.object(forKey: url.path as NSString) { return i }
        guard let i = UIImage(contentsOfFile: url.path)?.preparingForDisplay() else { return nil }
        cache.setObject(i, forKey: url.path as NSString)
        return i
    }
}
