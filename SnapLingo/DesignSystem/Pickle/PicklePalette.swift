//
//  PicklePalette.swift
//  SnapLingo
//
//  六种主题色。配法都一样：很浅的底、深一档的色块、鲜艳的线条、很深的字，再加一个亮色。
//  亮色只给「拍照」和「选中的那一个」用，别处不用。每个颜色都有浅色和深色两套。
//

import SwiftUI
import UIKit

nonisolated struct PicklePalette: Sendable {
    /// 浅色 / 深色模式的一对取值
    struct Pair: Sendable {
        let light: UInt32
        let dark: UInt32

        init(_ light: UInt32, _ dark: UInt32) {
            self.light = light
            self.dark = dark
        }
    }

    enum Role: Sendable {
        /// 页面底色
        case paper
        /// 深一档的色块：「怎么说」和单词纸条
        case block
        /// 卡片：比底色再浅一点
        case card
        /// 文字和主按钮
        case ink
        /// 次要文字
        case muted
        /// 手绘的线条
        case line
        /// 亮色
        case accent
        /// 亮色上面的文字
        case onAccent
    }

    let paper, block, card, ink, muted, line, accent, onAccent: Pair

    func pair(_ role: Role) -> Pair {
        switch role {
        case .paper: paper
        case .block: block
        case .card: card
        case .ink: ink
        case .muted: muted
        case .line: line
        case .accent: accent
        case .onAccent: onAccent
        }
    }

    // MARK: 取值

    static let storageKey = "homeTheme"
    static let standardKey = "stone"

    static let all: [String: PicklePalette] = [
        "sand": PicklePalette(
            paper: .init(0xFEF4D6, 0x25110D), block: .init(0xFCE08C, 0x54261E), card: .init(0xFFFBEF, 0x341B16),
            ink: .init(0x4F241C, 0xF4EDD7), muted: .init(0x724E41, 0xB9B198), line: .init(0xD0401B, 0xFC8E72),
            accent: .init(0xFFA94D, 0xF2A451), onAccent: .init(0x4F241C, 0x4F241C)
        ),
        "blush": PicklePalette(
            paper: .init(0xFFEBEC, 0x251012), block: .init(0xFEC9CE, 0x53242A), card: .init(0xFFF7F8, 0x341A1D),
            ink: .init(0x5C1B26, 0xFFE6E8), muted: .init(0x7D454E, 0xC6A8AB), line: .init(0xD02C2E, 0xFE8B82),
            accent: .init(0xFEA664, 0xF89F5C), onAccent: .init(0x5C1B26, 0x5C1B26)
        ),
        "sage": PicklePalette(
            paper: .init(0xEBF7E8, 0x031C15), block: .init(0xC4E7C2, 0x0F3E32), card: .init(0xF7FCF6, 0x0A2921),
            ink: .init(0x123B30, 0xE1F2E0), muted: .init(0x3D6155, 0xA4B7A3), line: .init(0x107550, 0x6EC69D),
            accent: .init(0xFFAD70, 0xF8A05B), onAccent: .init(0x123B30, 0x123B30)
        ),
        "lilac": PicklePalette(
            paper: .init(0xF5ECFB, 0x1E1221), block: .init(0xE2CCF4, 0x44294C), card: .init(0xFBF8FD, 0x2B1C2F),
            ink: .init(0x3F2447, 0xF3E8FC), muted: .init(0x634C6B, 0xB8ABC2), line: .init(0xAF2D8A, 0xED8BCA),
            accent: .init(0xFEB38D, 0xFD9B67), onAccent: .init(0x3F2447, 0x3F2447)
        ),
        "sky": PicklePalette(
            paper: .init(0xE5F4FD, 0x0B1827), block: .init(0xB6DEF4, 0x1B3755), card: .init(0xF5FBFE, 0x142436),
            ink: .init(0x19324D, 0xDAF1FE), muted: .init(0x425970, 0x9CB6C4), line: .init(0xCD3E1D, 0xFD8E74),
            accent: .init(0xF8CA5F, 0xDEB042), onAccent: .init(0x19324D, 0x19324D)
        ),
        "stone": PicklePalette(
            paper: .init(0xF7F0E5, 0x1F140E), block: .init(0xE8D7BA, 0x40322A), card: .init(0xFCF9F5, 0x2C2019),
            ink: .init(0x32261F, 0xF7EBD7), muted: .init(0x594E47, 0xBDAF99), line: .init(0x365598, 0x8CB0FB),
            accent: .init(0xFFAC5E, 0xF4A254), onAccent: .init(0x32261F, 0x32261F)
        )
    ]

    static func named(_ key: String?) -> PicklePalette {
        all[key ?? standardKey] ?? all[standardKey]!
    }

    /// 固定某个主题的颜色（新页面用这个，换主题时会带动画）
    func color(_ role: Role) -> Color {
        let pair = pair(role)
        return Color(uiColor: UIColor { Self.uiColor($0.userInterfaceStyle == .dark ? pair.dark : pair.light) })
    }

    /// 一直跟着用户选的主题走的颜色（给还没重画的旧页面用）
    static func following(_ role: Role) -> Color {
        Color(uiColor: UIColor { traits in
            let pair = named(UserDefaults.standard.string(forKey: storageKey)).pair(role)
            return uiColor(traits.userInterfaceStyle == .dark ? pair.dark : pair.light)
        })
    }

    private static func uiColor(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// 页面里取颜色用：@Environment(\.pickle) private var pickle
nonisolated struct PickleColors: Sendable {
    let paper, block, card, ink, muted, line, accent, onAccent: Color

    init(theme key: String? = nil) {
        let palette = PicklePalette.named(key)
        paper = palette.color(.paper)
        block = palette.color(.block)
        card = palette.color(.card)
        ink = palette.color(.ink)
        muted = palette.color(.muted)
        line = palette.color(.line)
        accent = palette.color(.accent)
        onAccent = palette.color(.onAccent)
    }
}

nonisolated private struct PickleColorsKey: EnvironmentKey {
    static let defaultValue = PickleColors()
}

extension EnvironmentValues {
    nonisolated var pickle: PickleColors {
        get { self[PickleColorsKey.self] }
        set { self[PickleColorsKey.self] = newValue }
    }
}
