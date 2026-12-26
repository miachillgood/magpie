//
//  ReviewSections.swift
//  SnapLingo
//
//  复习页的二级页面，和最下面的词库入口。
//

import SwiftUI

/// 复习页里的二级页面
enum ReviewRoute: Hashable {
    case library(WordsFilter, searching: Bool = false)
    case month(Date)
    /// 错词重练列表
    case mistakes
    /// 一个文件夹或一个分类里的词
    case collection(CollectionWordsView.Source)
    /// 批量导入
    case importPack
    /// 我的词集
    case packs
}

/// 「全部 40 个词」：进词库
struct AllWordsRow: View {
    var progress: LearningProgress

    var body: some View {
        NavigationLink(value: ReviewRoute.library(.all)) {
            PickleRowTitle(
                text: String(localized: "review.all", defaultValue: "全部**\(progress.total) 个词**", comment: "Row that opens the word library, like \"All 40 words\". The part inside ** ** is italic"),
                note: progress.mastered > 0
                    ? String(localized: "review.mastered", defaultValue: "\(progress.mastered) 个已掌握", comment: "Small note on the row that opens the word library: how many words are mastered")
                    : nil
            )
        }
        .buttonStyle(.plain)
    }
}
