//
//  HomeHero.swift
//  SnapLingo
//
//  首页最上面要放什么：哪一天的照片、哪几个词、按钮做什么。画面在 PickupHero 里。
//

import SwiftUI

// MARK: - 内容

/// 句子里的一段
enum HeadlinePiece: Hashable {
    /// 灰色小字，单独一行（今天在）；place 是句子里的街区名，加粗加图钉突出
    case caption(String, place: String? = nil)
    case text(String)
    /// 场景图标 + 蓝色胶囊里的地点关键词 + 其余部分（Little Bird｜咖啡菜单）
    case place(symbol: String, highlight: String, rest: String)
    /// 荧光笔框住的数字
    case marker(String)
    case emoji(String)

    var plainText: String {
        switch self {
        case .caption(let text, _), .text(let text), .emoji(let text), .marker(let text): text
        case .place(_, let highlight, let rest): highlight + rest
        }
    }

    var isCaption: Bool {
        if case .caption = self { true } else { false }
    }

    /// 把一句本地化后的话拆成文字和荧光笔数字：`**5**` 是要框住的部分。
    /// 各语言可以按自己的语序放数字（捡到 **5** 个新词 / Picked up **5** new words / **5**個の新しい単語）
    static func phrase(_ text: String) -> [HeadlinePiece] {
        text.components(separatedBy: "**").enumerated().compactMap { index, part in
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }
            return index.isMultiple(of: 2) ? .text(trimmed) : .marker(trimmed)
        }
    }
}

enum HeroChip {
    /// 英文单词，点开看详情
    case word(VocabWord)
    case sample(SampleScene)
    /// 纯文字释义
    case text(String)

    var title: String {
        switch self {
        case .word(let word): word.word
        case .sample(let sample): sample.title
        case .text(let text): text
        }
    }
}

enum HomeHeroAction {
    case openScan(Scan)
    case openSample(SampleScene)
    case openWord(VocabWord)
    case study
    /// 学某一天拍到的词
    case studyDay(Date)
    /// 学某一张照片上的词
    case studyScan(UUID)
    case scan
}

struct HomeHeroContent {
    var mood: HomeMood
    var label: String
    var lines: [[HeadlinePiece]]
    var chips: [HeroChip]
    var chipsNote: String?
    var action: HomeHeroAction
    var actionTitle: String
    var actionSymbol: String
    /// 照片墙上的照片（最近一次拍照那天的）
    var photos: [Scan]

    /// 读屏用的整句
    var sentence: String {
        lines.map { $0.map(\.plainText).joined(separator: " ") }.joined(separator: " ")
    }

    /// 相机图标放在文字前面，箭头放在后面
    var symbolLeads: Bool {
        if case .scan = action { true } else { false }
    }

    /// 几张照片的街区：都一样才返回（空的不算）；有不一样的就不写街区
    static func sharedNeighborhood(_ names: [String]) -> String? {
        let names = Set(names.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        return names.count == 1 ? names.first : nil
    }

    /// 把场景名拆成“关键词 + 其余”：店名放进胶囊，后面的场景名词照常显示。
    /// 有 placeName（拍照时 Claude 认出的店名）就按它拆；旧数据没有，就用正则猜「英文店名 + 中日韩文字」
    static func place(symbol: String, title: String, placeName: String = "", suffix: String = "") -> HeadlinePiece {
        let suffix = suffix.trimmingCharacters(in: .whitespaces).isEmpty ? "" : suffix
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        let name = placeName.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty, let range = trimmed.range(of: name, options: [.caseInsensitive, .anchored]) {
            let rest = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty {
                return .place(symbol: symbol, highlight: String(trimmed[range]), rest: rest + suffix)
            }
        }
        if let range = trimmed.range(of: #"^[A-Za-z0-9'&.\- ]+?(?=\s*[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}])"#, options: .regularExpression) {
            let highlight = String(trimmed[range]).trimmingCharacters(in: .whitespaces)
            let rest = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !highlight.isEmpty && !rest.isEmpty {
                return .place(symbol: symbol, highlight: highlight, rest: rest + suffix)
            }
        }
        return .place(symbol: symbol, highlight: trimmed, rest: suffix)
    }
}
