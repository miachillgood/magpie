//
//  WidgetBridge.swift
//  SnapLingo
//
//  把今天要学的词和最近捡到的词写给小组件；把小组件上点的「忘了 / 记得」导入词库。
//

import Foundation
import SwiftData
import WidgetKit

@MainActor
enum WidgetBridge {
    private static var last: WidgetSnapshot?

    /// 计划变了（学完一轮、存了新词、换了主题）就整份重写；内容没变不动，省得小组件白刷新
    static func update(plan: DailyPlan, words: [VocabWord], now: Date = Date()) {
        guard !SnapLingoApp.isDemoPreview else { return }
        let snapshot = snapshot(plan: plan, words: words, now: now)
        guard snapshot != last, WidgetStore.save(snapshot) else { return }
        last = snapshot
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func snapshot(plan: DailyPlan, words: [VocabWord], now: Date = Date(), calendar: Calendar = .current) -> WidgetSnapshot {
        let byID = Dictionary(words.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let newIDs = Set(plan.newIDs)
        let due = (plan.reviewIDs + plan.newIDs).prefix(WidgetStore.maxDue).compactMap { byID[$0] }
        let recent = words.filter { !$0.excludedFromReview && !$0.gloss.isEmpty }
            .sorted { $0.addedAt > $1.addedAt }
            .prefix(WidgetStore.maxRecent)
        return WidgetSnapshot(
            day: calendar.startOfDay(for: now),
            theme: UserDefaults.standard.string(forKey: HomeTheme.storageKey) ?? HomeTheme.standard.rawValue,
            due: due.map { card($0, isNew: newIDs.contains($0.id)) },
            recent: recent.map { card($0, isNew: $0.state == .new) },
            done: plan.doneToday,
            total: plan.doneToday + plan.remaining
        )
    }

    private static func card(_ word: VocabWord, isNew: Bool) -> WatchCard {
        WatchCard(id: word.id, word: String(word.word.prefix(60)), phonetic: String(word.phonetic.prefix(60)),
                  meaning: String((word.gloss.isEmpty ? word.explanation : word.gloss).prefix(80)),
                  example: String(word.exampleSentence.prefix(160)), exampleTranslation: "", isNew: isNew)
    }

    /// 导入在小组件上评的分。和手表走同一个入口：同一条只会算一次，导入成功才删文件
    static func importRatings(context: ModelContext) {
        guard !SnapLingoApp.isDemoPreview else { return }
        for rating in WidgetStore.pendingRatings() {
            do {
                _ = try WatchEventImporter.apply(.rating(rating), context: context)
                WidgetStore.remove(rating)
            } catch {
                // 留着文件，下次打开再试
                return
            }
        }
    }
}
