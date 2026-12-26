//
//  PickleType.swift
//  SnapLingo
//
//  标题：一句话里一半是粗体、一半是手写（或衬线斜体）。文案里用 ** 括起来的部分是手写的那一半。
//  手写字体只有英文字母和数字；换成别的语言时自动退回衬线斜体或系统粗体，不会混着两种字。
//

import CoreText
import SwiftUI
import UIKit

enum PickleFont {
    static let hand = "PickleHand-Regular"
    static let serif = "PickleSerif-Regular"
    static let serifItalic = "PickleSerif-Italic"
    static let serifBoldItalic = "PickleSerif-BoldItalic"

    /// 启动时登记打包进来的字体（都是 OFL 开源字体，授权书放在 PickleFonts 里）
    static func register() {
        for name in [hand, serif, serifItalic, serifBoldItalic] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// 这个字体里是不是每个字都有
    static func covers(_ text: String, font name: String) -> Bool {
        guard let font = UIFont(name: name, size: 12) else { return false }
        let characters = Array(text.utf16)
        guard !characters.isEmpty else { return false }
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        return CTFontGetGlyphsForCharacters(font as CTFont, characters, &glyphs, characters.count)
    }

    /// 手写体；这句话里有手写体没有的字时退回衬线斜体，再不行用系统粗体
    static func handwriting(for text: String, size: CGFloat) -> Font {
        if covers(text, font: hand) { return .custom(hand, fixedSize: size) }
        // 手写体的字面小，退回别的字体时要缩小才一样大
        if covers(text, font: serifItalic) { return .custom(serifItalic, fixedSize: size * 0.76) }
        return .system(size: size * 0.64, weight: .bold)
    }

    static func italic(for text: String, size: CGFloat) -> Font {
        covers(text, font: serifItalic) ? .custom(serifItalic, fixedSize: size) : .system(size: size * 0.84, weight: .semibold)
    }

    static func roman(for text: String, size: CGFloat) -> Font {
        covers(text, font: serif) ? .custom(serif, fixedSize: size) : .system(size: size * 0.84, weight: .semibold)
    }
}

/// 大标题。`Today I **picked up**`
struct PickleTitle: View {
    enum Style {
        /// 粗体 + 手写（做事的页面：首页、怎么说、某一天）
        case hand
        /// 衬线 + 衬线斜体（看东西的页面：复习、这周）
        case serif
    }

    var text: String
    var style: Style = .hand
    /// 粗体（或衬线）那一半的字号
    var size: CGFloat = 40
    /// 最多几行（照片的名字可能很长）
    var lines = 1

    /// 跟着系统的「字体大小」放大
    @ScaledMetric(relativeTo: .largeTitle) private var typeScale: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Text(attributed)
            .lineLimit(typeSize.isAccessibilitySize ? max(3, lines) : lines)
            .minimumScaleFactor(0.55)
            .accessibilityLabel(text.replacingOccurrences(of: "**", with: ""))
            .accessibilityAddTraits(.isHeader)
    }

    /// 名字里最后一个词用斜体：Bakery **counter**；只有一个词就整个用斜体
    static func lastWordItalic(_ name: String) -> String {
        guard let space = name.lastIndex(of: " ") else { return "**\(name)**" }
        return "\(name[..<space]) **\(name[name.index(after: space)...])**"
    }

    private var attributed: AttributedString {
        let size = size * min(typeScale, 1.5)
        return text.components(separatedBy: "**").enumerated().reduce(into: AttributedString()) { result, part in
            guard !part.element.isEmpty else { return }
            var piece = AttributedString(part.element)
            let emphasised = !part.offset.isMultiple(of: 2)
            switch (style, emphasised) {
            case (.hand, false):
                piece.font = .system(size: size, weight: .bold)
                piece.kern = -size * 0.045
            case (.hand, true):
                piece.font = PickleFont.handwriting(for: part.element, size: size * 1.56)
                piece.kern = -size * 0.05
            case (.serif, false):
                piece.font = PickleFont.roman(for: part.element, size: size * 1.16)
                piece.kern = -size * 0.035
            case (.serif, true):
                piece.font = PickleFont.italic(for: part.element, size: size * 1.16)
                piece.kern = -size * 0.035
            }
            result += piece
        } + tail
    }

    /// 手写体和斜体最后一个字母会伸出字框，后面垫一个小空格，免得被裁掉一点
    private var tail: AttributedString {
        var space = AttributedString("\u{00A0}")
        space.font = .system(size: size * min(typeScale, 1.5) * (typeScale > 1.2 ? 0.8 : 0.4))
        return space
    }
}

/// 左上角的字标
struct PickleWordmark: View {
    @Environment(\.pickle) private var pickle

    var body: some View {
        Text(verbatim: "Pickle")
            .font(.custom(PickleFont.serifBoldItalic, fixedSize: 29))
            .kerning(-0.9)
            .foregroundStyle(pickle.ink)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
    }
}
