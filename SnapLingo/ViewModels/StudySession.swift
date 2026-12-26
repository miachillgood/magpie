//
//  StudySession.swift
//  SnapLingo
//

import Foundation
import SwiftData

/// 一次学习会话：先复习到期的词，再学新词；“不会”的词在本轮稍后再出现
@Observable
final class StudySession {
    struct Card: Identifiable, Equatable {
        let id = UUID()
        let word: VocabWord
        let isNew: Bool
        /// 还没到期、顺便再看一遍的词：评分不改变复习安排
        var isPractice = false
        /// 第几次出现（0 = 第一次）
        let attempt: Int

        static func == (lhs: Card, rhs: Card) -> Bool { lhs.id == rhs.id }
    }

    static let maxAttempts = 3

    let scope: StudyScope
    private(set) var queue: [Card]
    private(set) var position = 0
    var revealed = false
    /// 点了“不会”、翻过来看意思，等用户点“下一个”才真正记下这次评分
    var missedCurrent = false
    /// 每个词第一次的评分（决定排期）
    private(set) var firstRatings: [UUID: ReviewRating] = [:]
    private(set) var newWordIDs: Set<UUID> = []
    private(set) var lastRating: ReviewRating?
    private(set) var ratingCount = 0
    let initialCount: Int
    /// 保留最近一次评分，直到下一次评分或结束本轮。
    private(set) var pendingUndo: Undo?

    struct Undo {
        let word: VocabWord
        let srs: SRSState
        let introducedAt: Date?
        let mistakeAt: Date?
        let levelScore: Double?
        let firstRating: ReviewRating?
        var log: ReviewLog?
        var retryIndex: Int?
        let previousRating: ReviewRating?
        /// 这个词的熟悉度记录原来的样子；nil 表示原来没有，撤销时删掉新建的那条
        let familiarity: FamiliaritySnapshot?
        let position: Int
    }

    struct FamiliaritySnapshot {
        let confidence: Double
        let evidenceCount: Int
        let lastSourceRaw: String
        let updatedAt: Date
    }

    init(scope: StudyScope, reviews: [VocabWord], news: [VocabWord], practice: [VocabWord] = []) {
        self.scope = scope
        let reviewCards = reviews.map { Card(word: $0, isNew: false, attempt: 0) }
        let newCards = news.map { Card(word: $0, isNew: true, attempt: 0) }
        let practiceCards = practice.map { Card(word: $0, isNew: false, isPractice: true, attempt: 0) }
        let cards = reviewCards + newCards + practiceCards
        self.queue = cards
        self.initialCount = cards.count
        self.newWordIDs = Set(news.map(\.id))
    }

    var current: Card? { position < queue.count ? queue[position] : nil }
    var isFinished: Bool { current == nil }
    var completedCount: Int { firstRatings.count }
    /// 这一轮评过分的词，按出现顺序，不重复
    var practisedWords: [VocabWord] {
        var seen = Set<UUID>()
        return queue.map(\.word).filter { firstRatings[$0.id] != nil && seen.insert($0.id).inserted }
    }
    private(set) var recoveredIDs: Set<UUID> = []
    var isRetrying: Bool { (current?.attempt ?? 0) > 0 }
    var retriesRemaining: Int { isRetrying ? queue.count - position : 0 }
    var progress: Double {
        guard !isFinished else { return 1 }
        if isRetrying {
            let missed = initialCount - rememberedCount
            return 1 - Double(retriesRemaining) / Double(max(1, missed))
        }
        return Double(completedCount) / Double(initialCount)
    }

    // 结算时每个词只落入「首次答对、重练答对、还需练习」其中一组。
    var needsPracticeCount: Int { completedCount - rememberedCount - recoveredIDs.count }

    var newLearnedCount: Int { firstRatings.keys.filter(newWordIDs.contains).count }
    var reviewedCount: Int { completedCount - newLearnedCount }
    var rememberedCount: Int { firstRatings.values.filter(\.isSuccess).count }

    /// 某个评分会把下次复习安排到几天后（本轮重试的卡不改排期）
    func previewInterval(for rating: ReviewRating) -> Int? {
        guard let card = current, card.attempt == 0, !card.isPractice else { return nil }
        return SpacedRepetition.schedule(card.word.srs, rating: rating, on: Date(), seed: Self.seed(for: card.word)).intervalDays
    }

    private static func seed(for word: VocabWord) -> UInt64 {
        SpacedRepetition.seed(for: word.id, reviewCount: word.repetitions + word.lapses)
    }

    func rate(_ rating: ReviewRating, context: ModelContext) {
        guard let card = current else { return }
        let word = card.word
        let now = Date()
        // 学习过程中手表可能已交回这张卡。当前动作只算练习。
        let watchReviewed = word.lastReviewedAt.map { date in
            guard Calendar.current.isDate(date, inSameDayAs: now) else { return false }
            let id = word.id
            let start = Calendar.current.startOfDay(for: now)
            return (try? context.fetchCount(FetchDescriptor<ReviewLog>(predicate: #Predicate {
                $0.wordID == id && $0.fromWatch && $0.reviewedAt >= start
            }))) ?? 0 > 0
        } ?? false
        let scheduled = card.attempt == 0 && !card.isPractice && !watchReviewed
        let settings = scheduled ? UserSettings.current(in: context) : nil
        let familiarity = scheduled ? Self.familiarity(for: word, in: context) : nil
        var undo = Undo(
            word: word, srs: word.srs, introducedAt: word.introducedAt,
            mistakeAt: word.mistakeAt, levelScore: settings?.levelScore,
            firstRating: firstRatings[word.id], log: nil, retryIndex: nil,
            previousRating: lastRating,
            familiarity: familiarity.map {
                FamiliaritySnapshot(confidence: $0.confidence, evidenceCount: $0.evidenceCount,
                                    lastSourceRaw: $0.lastSourceRaw, updatedAt: $0.updatedAt)
            },
            position: position
        )

        // 只有首轮影响排期和今日计数。重练答对后更新本轮统计和错词标记。
        if card.attempt > 0 && rating.isSuccess {
            recoveredIDs.insert(word.id)
            word.mistakeAt = nil
            try? context.save()
        }

        if card.attempt == 0 && !scheduled {
            // 顺便再看一遍：只记本轮结果和错词标记，不改排期、不写复习记录
            word.mistakeAt = MeStats.mistakeAt(after: rating, previous: word.mistakeAt, now: now)
            firstRatings[word.id] = rating
            try? context.save()
        } else if card.attempt == 0 {
            // 排期、复习记录、错词标记、熟悉度、水平分（手表传回来的评分也走这里）
            undo.log = ReviewApplier.apply(rating, to: word, at: now, context: context)
            firstRatings[word.id] = rating
        }

        if rating == .again && card.attempt + 1 < StudySession.maxAttempts {
            let retry = Card(word: word, isNew: card.isNew, isPractice: card.isPractice, attempt: card.attempt + 1)
            undo.retryIndex = queue.count
            queue.append(retry)
        }

        pendingUndo = undo
        lastRating = rating
        ratingCount += 1
        revealed = false
        missedCurrent = false
        position += 1
    }

    /// 撤销最近一次评分：词、复习记录、等级分、熟悉度都回到点之前，卡片重新出现
    func undoLast(context: ModelContext) {
        guard let undo = pendingUndo else { return }
        pendingUndo = nil
        let word = undo.word
        if let log = undo.log {
            word.srs = WatchSync.decode(SRSState.self, from: log.stateBefore) ?? undo.srs
            if log.wasNew { word.introducedAt = undo.introducedAt }
        }
        word.mistakeAt = undo.mistakeAt
        if let score = undo.levelScore { UserSettings.current(in: context).levelScore = score }
        if let log = undo.log { context.delete(log) }
        if undo.log != nil, let existing = Self.familiarity(for: word, in: context) {
            if let old = undo.familiarity {
                existing.confidence = old.confidence
                existing.evidenceCount = old.evidenceCount
                existing.lastSourceRaw = old.lastSourceRaw
                existing.updatedAt = old.updatedAt
            } else {
                context.delete(existing)
            }
        }
        recoveredIDs.remove(word.id)
        firstRatings[word.id] = undo.firstRating
        try? context.save()

        if let index = undo.retryIndex { queue.remove(at: index) }
        position = undo.position
        revealed = false
        missedCurrent = false
        lastRating = undo.previousRating
        ratingCount -= 1
    }

    private static func familiarity(for word: VocabWord, in context: ModelContext) -> WordFamiliarity? {
        let key = word.normalizedForm
        return try? context.fetch(FetchDescriptor<WordFamiliarity>(predicate: #Predicate { $0.normalizedForm == key })).first
    }

    // MARK: - 创建

    static func make(scope: StudyScope, context: ModelContext, now: Date = Date()) -> StudySession {
        let settings = UserSettings.current(in: context)
        let words = StudyStore.words(context)
        switch scope {
        case .today(let extraNew):
            let startOfToday = Calendar.current.startOfDay(for: now)
            let plan = StudyStore.plan(
                settings: settings,
                words: words,
                logs: StudyStore.logs(since: startOfToday, context),
                extraNew: extraNew,
                now: now
            )
            let byID = Dictionary(words.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return StudySession(
                scope: scope,
                reviews: plan.reviewIDs.compactMap { byID[$0] },
                news: plan.newIDs.compactMap { byID[$0] }
            )

        case .scan(let scanID):
            let descriptor = FetchDescriptor<Scan>(predicate: #Predicate { $0.id == scanID })
            let scanWords = (try? context.fetch(descriptor).first)?.words ?? []
            let parts = split(scanWords, now: now)
            return StudySession(scope: scope, reviews: parts.reviews, news: parts.news)

        case .day(let day):
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: day)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
            let descriptor = FetchDescriptor<Scan>(predicate: #Predicate { $0.createdAt >= start && $0.createdAt < end })
            // 场景和单词是多对多，同一个词可能出现在这天的好几个场景里
            var seen = Set<UUID>()
            let recordDescriptor = FetchDescriptor<LearningRecord>(predicate: #Predicate { $0.createdAt >= start && $0.createdAt < end })
            let captured = ((try? context.fetch(descriptor)) ?? [])
                .filter { !$0.isSamplePhoto }
                .flatMap(\.words)
            let saved = ((try? context.fetch(recordDescriptor)) ?? []).flatMap(\.words)
            var dayWords = (captured + saved).filter { seen.insert($0.id).inserted }
            if dayWords.isEmpty {
                let logs = StudyStore.logs(since: start, context)
                let ids = Set(ReviewDays.logs(on: day, in: logs).map(\.wordID))
                dayWords = words.filter { ids.contains($0.id) }
            }
            let parts = split(dayWords, now: now)
            return StudySession(scope: scope, reviews: parts.reviews, news: parts.news, practice: parts.notDue)

        case .words(let ids):
            let byID = Dictionary(words.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let parts = split(ids.compactMap { byID[$0] }, now: now)
            return StudySession(scope: scope, reviews: parts.reviews, news: parts.news, practice: parts.notDue)
        }
    }

    /// 到期的（最逾期的在前）、新词（先保存的在前）、还没到期的学过的词
    private static func split(_ words: [VocabWord], now: Date) -> (reviews: [VocabWord], news: [VocabWord], notDue: [VocabWord]) {
        let today = Calendar.current.startOfDay(for: now)
        let active = words.filter { !$0.excludedFromReview }
        let reviews = active.filter { $0.isDue(today: today) }.sorted { $0.dueDate < $1.dueDate }
        let news = active.filter { $0.state == .new }.sorted { $0.addedAt < $1.addedAt }
        let notDue = active.filter { $0.state != .new && $0.dueDate > today }.sorted { $0.dueDate < $1.dueDate }
        return (reviews, news, notDue)
    }
}
