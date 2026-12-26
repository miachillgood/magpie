//
//  PhotoWordOverlay.swift
//  SnapLingo
//

import SwiftUI
import UIKit

/// 照片上单词框的样式
enum TokenHighlight: Equatable {
    /// 不显示，但可以点
    case none
    /// 候选词（下面划一道）
    case candidate
    /// 已选中（圈起来）
    case selected
    /// 已在词库（白线）
    case saved
}

/// 在照片上叠加可点击的单词框
struct PhotoWordOverlay: View {
    var image: UIImage
    var tokens: [OCRToken]
    var highlight: (OCRToken) -> TokenHighlight
    var onTap: ((OCRToken) -> Void)?

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .overlay {
                GeometryReader { proxy in
                    let size = proxy.size
                    ForEach(tokens) { token in
                        let style = highlight(token)
                        let rect = CGRect(
                            x: token.rect.minX * size.width,
                            y: token.rect.minY * size.height,
                            width: token.rect.width * size.width,
                            height: token.rect.height * size.height
                        ).insetBy(dx: -3, dy: -2)

                        TokenBox(style: style)
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                            .onTapGesture { onTap?(token) }
                            .allowsHitTesting(onTap != nil)
                            .accessibilityHidden(style == .none)
                            .accessibilityLabel(token.text)
                            .accessibilityAddTraits(style == .selected ? [.isButton, .isSelected] : .isButton)
                    }
                }
            }
    }
}

/// 选中的词用笔圈起来；挑出来还没选的在下面划一道；已经在词库里的划一道白线
private struct TokenBox: View {
    var style: TokenHighlight
    @Environment(\.pickle) private var pickle

    var body: some View {
        Color.white.opacity(0.001)
            .overlay(alignment: .bottom) {
                switch style {
                case .candidate: underline(pickle.accent)
                case .saved: underline(.white)
                case .none, .selected: EmptyView()
                }
            }
            .overlay {
                if style == .selected {
                    WordRing(lineWidth: 2.6, onPhoto: true)
                        .padding(.horizontal, -9)
                        .padding(.vertical, -7)
                        .shadow(color: .black.opacity(0.25), radius: 1)
                }
            }
            .contentShape(.rect)
    }

    private func underline(_ color: Color) -> some View {
        Capsule()
            .fill(color)
            .frame(height: 3)
            .rotationEffect(.degrees(-1))
            .offset(y: 3)
            .shadow(color: .black.opacity(0.35), radius: 1)
    }
}
