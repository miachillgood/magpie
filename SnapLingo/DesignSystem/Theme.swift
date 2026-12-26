//
//  Theme.swift
//  SnapLingo
//
//  设计 token。颜色都从 PicklePalette 来，跟着用户选的主题色走。
//

import SwiftUI
import UIKit

extension Color {
    /// 浅色 / 深色两套取值
    init(light: UIColor, dark: UIColor) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

/// 旧页面用的颜色名字，都对应到当前主题；新页面直接用 @Environment(\.pickle)
enum Theme {
    /// 强调色：主题里的线条色
    static var brand: Color { PicklePalette.following(.line) }
    static var brandSoft: Color { PicklePalette.following(.block) }

    /// 墨色：主要文字和主按钮
    static var ink: Color { PicklePalette.following(.ink) }
    /// 墨色按钮上的文字
    static var onInk: Color { PicklePalette.following(.paper) }

    /// 纸张底色
    static var paper: Color { PicklePalette.following(.paper) }
    /// 卡片
    static var card: Color { PicklePalette.following(.card) }
    /// 卡片里的小块
    static var insetFill: Color { PicklePalette.following(.block).opacity(0.42) }
    static var hairline: Color { PicklePalette.following(.ink).opacity(0.1) }
    static var dot: Color { PicklePalette.following(.ink).opacity(0.07) }

    /// 今日计划：新词 / 复习
    static var newWords: Color { PicklePalette.following(.line) }
    static var reviews: Color { PicklePalette.following(.ink) }

    // 语义色
    static let success = Color(light: UIColor(hex: 0x315A45), dark: UIColor(hex: 0x8EA499))
    static let danger = Color(light: UIColor(hex: 0xA84E3D), dark: UIColor(hex: 0xB97164))

    // 兼容旧名字
    static var pageBackground: Color { paper }
    static var cardBackground: Color { card }

    // MARK: 首页（照片墙）

    /// 奶油色底
    static var cream: Color { PicklePalette.following(.paper) }
    /// 下方的白色底板
    static var sheet: Color { PicklePalette.following(.card) }
    /// 墨色（首页用）
    static var homeInk: Color { PicklePalette.following(.ink) }
    static var homeMuted: Color { PicklePalette.following(.muted) }
    /// 蜡笔插画页（欢迎、介绍）的米白纸底，和插画的白纸融在一起；这几页固定浅色
    static let sketchPaper = Color(UIColor(hex: 0xFDFCF5))
    /// 蜡笔插画里的亮黄（字标的光芒、下划线）
    static let sketchYellow = Color(UIColor(hex: 0xF3C934))
    /// 亮色：数字高亮、New! 标签
    static var marker: Color { PicklePalette.following(.accent) }
    /// 地点胶囊
    static var placeChip: Color { PicklePalette.following(.block) }
    /// 快门外圈
    static var shutterRing: Color { PicklePalette.following(.accent) }
    /// 手画的闪光线
    static var sparkle: Color { PicklePalette.following(.accent) }
    /// 连续天数胶囊
    static var streakFill: Color { PicklePalette.following(.block) }
    /// 复习页主题色下面过渡到的浅色
    static var mist: Color { PicklePalette.following(.paper) }
    /// 日期圆点：拍过东西的日子（按词数调深浅）
    static var dayDot: Color { PicklePalette.following(.line) }
}

// MARK: - 淡底色

/// 以前每一类有自己的淡色；现在一个主题只有一种色块，名字留着给旧页面用
enum Pastel {
    static var peach: Color { PicklePalette.following(.block) }
    static var mint: Color { peach }
    static var pink: Color { peach }
    static var lavender: Color { peach }
    static var sky: Color { peach }
    static var butter: Color { peach }
    static var sage: Color { peach }
    static var sand: Color { peach }
}

extension SceneType {
    var pastel: Color { Pastel.peach }
}

extension ReviewRating {
    var tint: Color {
        switch self {
        case .again: Color(light: UIColor(hex: 0xE5484D), dark: UIColor(hex: 0xFF6369))
        case .hard:  Color(light: UIColor(hex: 0xE38A00), dark: UIColor(hex: 0xFFB224))
        case .good:  Theme.success
        case .easy:  Color(light: UIColor(hex: 0x0E9AB5), dark: UIColor(hex: 0x3DD6F0))
        }
    }

    var emoji: String {
        switch self {
        case .again: "😵‍💫"
        case .hard:  "🤔"
        case .good:  "😊"
        case .easy:  "😎"
        }
    }
}

extension WordState {
    var tint: Color {
        switch self {
        case .new:      .secondary
        case .learning: Theme.reviews
        case .mastered: Theme.success
        }
    }

    var emoji: String {
        switch self {
        case .new:      "📥"
        case .learning: "🧠"
        case .mastered: "🏅"
        }
    }
}

enum Spacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 28
}

enum Radius {
    static let small: CGFloat = 14
    static let card: CGFloat = 24
    static let hero: CGFloat = 32
}

// MARK: - 字体

enum Typography {
    /// 导航栏标题用粗体
    static func configureNavigationBar() {
        let appearance = UINavigationBar.appearance()
        let ink = UIColor(Theme.ink)
        appearance.largeTitleTextAttributes = [.font: font(.largeTitle, weight: .heavy), .foregroundColor: ink]
        appearance.titleTextAttributes = [.font: font(.headline, weight: .bold), .foregroundColor: ink]
    }

    private static func font(_ style: UIFont.TextStyle, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        return UIFont.systemFont(ofSize: base.pointSize, weight: weight)
    }
}

extension Font {
    /// 页面大标题（中文粗黑）
    static let display = Font.system(size: 34, weight: .heavy)
    static let displaySmall = Font.system(.title2, weight: .heavy)
    /// 英文单词：和标题同一种衬线体，像词典
    static let wordHero = word(48)
    static let wordTitle = Font.custom(PickleFont.serif, size: 31, relativeTo: .title)
    static let wordBody = Font.custom(PickleFont.serif, size: 22, relativeTo: .title3)
    static func word(_ size: CGFloat) -> Font { .custom(PickleFont.serif, fixedSize: size) }
    /// 大数字
    static let statNumber = Font.custom(PickleFont.serif, size: 31, relativeTo: .title)

    /// 卡片里的大数字
    static func brand(_ size: CGFloat) -> Font { .custom(PickleFont.serif, fixedSize: size * 1.12) }

    /// 手写的英文小字
    static func handwriting(_ size: CGFloat) -> Font { .custom(PickleFont.hand, fixedSize: size * 1.12) }
}
