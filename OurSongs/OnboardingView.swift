import SwiftUI

/// Two-step onboarding: pick who you are, then enter the shared code.
struct OnboardingView: View {
    @Environment(SongStore.self) private var store
    @State private var step = 0
    @State private var emoji = "🐰"
    @State private var code = ""
    @FocusState private var focused: Bool

    private let emojis = ["🐰", "🐻", "🐱", "🐶", "🦊", "🐥"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Back
            HStack {
                if step == 1 {
                    Button { withAnimation(DS.spring) { step = 0 } } label: {
                        Image(systemName: "chevron.left").font(.ds(20, .semibold)).foregroundStyle(DS.text)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(PressableStyle(scale: 0.9))
                    .transition(.opacity)
                }
                Spacer()
            }
            .frame(height: 44)
            .padding(.horizontal, 8)

            ZStack(alignment: .topLeading) {
                if step == 0 { whoStep.transition(.push(from: .trailing)) }
                else { codeStep.transition(.push(from: .trailing)) }
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)

            Spacer()

            BottomCTA {
                if step == 0 {
                    PrimaryButton(title: "다음") {
                        withAnimation(DS.spring) { step = 1 }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focused = true }
                    }
                } else {
                    PrimaryButton(title: "시작하기", enabled: code.count >= 4) {
                        Haptic.success()
                        store.myEmoji = emoji
                        store.roomCode = code.uppercased()
                    }
                }
            }
        }
        .background(DS.bg)
    }

    private var whoStep: some View {
        VStack(alignment: .leading, spacing: 40) {
            VStack(alignment: .leading, spacing: 10) {
                Text("우리 노래에서\n나를 뭐라고 부를까요?")
                    .font(.ds(26, .bold)).foregroundStyle(DS.text).lineSpacing(4)
                Text("노래를 추가하면 옆에 표시돼요")
                    .font(.ds(17)).foregroundStyle(DS.text3)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(emojis, id: \.self) { e in
                    Button {
                        Haptic.soft()
                        withAnimation(DS.spring) { emoji = e }
                    } label: {
                        Text(e).font(.system(size: 40))
                            .frame(maxWidth: .infinity, minHeight: 88)
                            .background(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(emoji == e ? DS.accentSoft : DS.fill)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .stroke(emoji == e ? DS.accent : .clear, lineWidth: 2)
                            )
                            .scaleEffect(emoji == e ? 1.0 : 0.97)
                    }
                    .buttonStyle(PressableStyle(scale: 0.93, dim: false))
                    .accessibilityIdentifier("emoji-\(e)")
                }
            }
        }
    }

    private var codeStep: some View {
        VStack(alignment: .leading, spacing: 40) {
            VStack(alignment: .leading, spacing: 10) {
                Text("둘만 아는 코드를\n입력해 주세요")
                    .font(.ds(26, .bold)).foregroundStyle(DS.text).lineSpacing(4)
                Text("같은 코드를 입력하면 같은 플레이리스트를 함께 써요")
                    .font(.ds(17)).foregroundStyle(DS.text3)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("우리 코드").font(.ds(14, .medium)).foregroundStyle(focused ? DS.accent : DS.text3)
                TextField("예: 0214", text: $code)
                    .font(.ds(24, .semibold))
                    .foregroundStyle(DS.text)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .accessibilityIdentifier("codeField")
                Rectangle()
                    .fill(focused ? DS.accent : DS.line)
                    .frame(height: focused ? 2 : 1)
            }
            .animation(DS.spring, value: focused)
        }
    }
}
