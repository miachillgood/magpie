//
//  ThemePage.swift
//  SnapLingo
//
//  「我的 → 主题色」：挑一个颜色，点了整个 App 跟着变。选中的那个用笔圈起来，和圈单词一样。
//  不放在欢迎页里问：第一次打开统一用米色，用熟了再来换。
//

import SwiftUI

struct ThemePage: View {
    @Environment(\.pickle) private var pickle
    @AppStorage(HomeTheme.storageKey) private var themeRaw = HomeTheme.standard.rawValue
    @ScaledMetric(relativeTo: .title) private var blob: CGFloat = 78

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PickleTitle(text: String(localized: "colour.title", defaultValue: "挑一个**颜色**", comment: "Title of the theme color page. The part inside ** ** is handwritten"))
                    .foregroundStyle(pickle.ink)
                    .padding(.horizontal, 24)

                SampleBag()
                    .padding(.top, 14)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 30) {
                    ForEach(HomeTheme.allCases) { theme in swatch(theme) }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 26)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(pickle.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .animation(.easeInOut(duration: 0.35), value: themeRaw)
        .sensoryFeedback(.selection, trigger: themeRaw)
    }

    private func swatch(_ theme: HomeTheme) -> some View {
        let isOn = HomeTheme(storedValue: themeRaw) == theme
        return Button {
            withAnimation(.easeInOut(duration: 0.35)) { themeRaw = theme.rawValue }
        } label: {
            ThemeBlob(theme: theme, side: min(blob, 104), selected: isOn)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(theme.title)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// 首页的样子缩小版：袋子和两张示例照片，看看颜色搭起来怎么样
private struct SampleBag: View {
    var body: some View {
        GeometryReader { proxy in
            let k = proxy.size.width / 390
            ZStack(alignment: .topLeading) {
                photo(.demoStreet, width: 128, height: 100, angle: -9, k: k).offset(x: 176 * k, y: 118 * k)
                photo(.demoBakery, width: 150, height: 138, angle: 7, k: k).offset(x: 212 * k, y: 14 * k)
                PickleBag()
                    .frame(width: 252 * k)
                    .offset(x: 8 * k, y: 8 * k)
            }
        }
        .aspectRatio(390.0 / 244.0, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func photo(_ image: ImageResource, width: CGFloat, height: CGFloat, angle: Double, k: CGFloat) -> some View {
        Image(image)
            .resizable()
            .scaledToFill()
            .frame(width: width * k, height: height * k)
            .clipShape(.rect(cornerRadius: 7 * k, style: .continuous))
            .rotationEffect(.degrees(angle))
    }
}
