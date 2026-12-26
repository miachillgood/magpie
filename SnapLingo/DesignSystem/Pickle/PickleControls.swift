//
//  PickleControls.swift
//  SnapLingo
//
//  按钮用系统的 Liquid Glass：形状、按下的反馈、深色模式、「增强对比度」都跟着系统走，只换成主题的颜色。
//

import SwiftUI

/// 页面底部的主按钮：整条
struct PickleBottomButton: View {
    var title: String
    var symbol: String? = "arrow.right"
    var action: () -> Void
    @Environment(\.pickle) private var pickle

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer(minLength: 8)
                if let symbol { Image(systemName: symbol) }
            }
            .font(.headline)
            .foregroundStyle(pickle.paper)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 42)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.roundedRectangle(radius: 24))
        .tint(pickle.ink)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }
}

/// 页面中间的小按钮：胶囊
struct PicklePillButton: View {
    var title: String
    var symbol: String?
    var action: () -> Void
    @Environment(\.pickle) private var pickle

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.headline)
            .foregroundStyle(pickle.paper)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 10)
            .frame(minHeight: 38)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .tint(pickle.ink)
    }
}

/// 朗读
struct PickleSpeakButton: View {
    var text: String
    private var speech = SpeechService.shared
    @Environment(\.pickle) private var pickle

    init(text: String) { self.text = text }

    var body: some View {
        Button {
            speech.speak(text)
        } label: {
            Image(systemName: "speaker.wave.2")
                .font(.system(size: 19, weight: .medium))
                .symbolEffect(.variableColor.iterative, isActive: speech.isSpeaking(text))
                .foregroundStyle(pickle.ink)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: speech.speakingText)
        .accessibilityLabel("朗读 \(text)")
    }
}

extension View {
    /// 贴在底部的按钮：下面垫一层从透明到页面底色的渐变，内容滚过来时不会和字叠在一起。
    /// 不用 safeAreaBar：它会跟着滚过来的照片变深变浅，按钮的颜色会跟着跳
    func pickleBottomBar(over color: Color, @ViewBuilder content: () -> some View) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            content()
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .background {
                    LinearGradient(
                        stops: [
                            .init(color: color.opacity(0), location: 0),
                            .init(color: color, location: 0.24)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .padding(.top, -20)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
                }
        }
    }
}
