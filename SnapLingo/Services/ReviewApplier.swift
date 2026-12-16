//
//  ReviewApplier.swift
//  SnapLingo
//
//  一个词「第一次」评分时要做的所有事：排下次复习、写复习记录、错词标记、熟悉度、水平分。
//  手机上的复习和手表传回来的评分都走这里，保证两边算出来的一样。
//

import Foundation
import SwiftData

enum ReviewApplier {
    /// 记下一次会改排期的评分。logID 给手表用：同一条评分重复送到时据此去重
    @discardableResult
    static func apply(_ rating: ReviewRating, to word: VocabWord, at now: Date = Date(), logID: UUID? = nil, context: ModelContext, save: Bool = true, calendar: Calendar = .current) -> ReviewLog {
        let settings = UserSettings.current(in: context)
        let before = word.srs
        let wasNew = word.state == .new
        word.mistakeAt = MeStats.mistakeAt(after: rating, previous: word.mistakeAt, now: now)

        let seed = SpacedRepetition.seed(for: word.id, reviewCount: word.repetitions + word.lapses)
        let next = SpacedRepetition.schedule(word.srs, rating: rating, on: now, seed: seed, calendar: calendar)
        word.srs = next
        word.lastReviewedAt = now
        if wasNew { word.introducedAt = now }

        let log = ReviewLog(wordID: word.id, word: word.word, rating: rating, wasNew: wasNew, intervalAfter: next.intervalDays, reviewedAt: now)
        log.stateBefore = WatchSync.encode(before)
        if let logID {
            log.id = logID
            log.fromWatch = true
        }
        context.insert(log)
        LevelService.recordFamiliarity(key: word.normalizedForm, confidence: LevelService.confidence(for: rating), source: .review, in: context)
        if wasNew {
            let delta = LevelService.firstSightDelta(rating: rating, wordLevel: word.cefr, userLevel: settings.level)
            settings.levelScore = LevelService.clamp(settings.levelScore + delta)
        }
        if save { try? context.save() }
        return log
    }

    @discardableResult
    static func apply(_ rating: WatchRating, context: ModelContext, calendar: Calendar = .current) -> Bool {
        (try? WatchEventImporter.apply(.rating(rating), context: context, calendar: calendar)) ?? false
    }

    /// 同一天只接受最先记入词库的评分。跨日补送不能覆盖较新的复习。
    static func stage(_ rating: WatchRating, context: ModelContext, calendar: Calendar = .current) throws -> Bool {
        guard let value = ReviewRating(rawValue: rating.ratingRaw) else { return false }
        let logID = rating.id
        let wordID = rating.wordID
        guard try context.fetchCount(FetchDescriptor<ReviewLog>(predicate: #Predicate { $0.id == logID })) == 0,
              let word = try context.fetch(FetchDescriptor<VocabWord>(predicate: #Predicate { $0.id == wordID })).first,
              !word.excludedFromReview else { return false }
        let date = rating.reviewedAt
        let logs = try context.fetch(FetchDescriptor<ReviewLog>(
            predicate: #Predicate { $0.wordID == wordID }, sortBy: [SortDescriptor(\.reviewedAt)]
        ))
        if logs.contains(where: { calendar.isDate($0.reviewedAt, inSameDayAs: date) }) ||
            word.lastReviewedAt.map({ calendar.isDate($0, inSameDayAs: date) }) == true { return false }

        if let index = logs.firstIndex(where: { $0.reviewedAt > date }) {
            let log = ReviewLog(wordID: wordID, word: word.word, rating: value, wasNew: false, intervalAfter: 0, reviewedAt: date)
            log.id = logID
            log.fromWatch = true
            context.insert(log)
            // 旧版本可能只剩部分历史，这时只补记，不用猜测的初始值改排期。
            if let latest = word.lastReviewedAt, let last = logs.last, latest > last.reviewedAt { return true }
            var history = logs
            history.insert(log, at: index)
            var state: SRSState
            var start = index
            if let checkpoint = WatchSync.decode(SRSState.self, from: logs[index].stateBefore) {
                state = checkpoint
            } else if logs.first?.wasNew == true {
                start = 0
                state = .fresh(on: history[0].reviewedAt, calendar: calendar)
            } else { return true }
            for entry in history[start...] {
                entry.stateBefore = WatchSync.encode(state)
                entry.wasNew = state.state == .new
                if entry.wasNew { word.introducedAt = entry.reviewedAt }
                let seed = SpacedRepetition.seed(for: wordID, reviewCount: state.repetitions + state.lapses)
                state = SpacedRepetition.schedule(state, rating: entry.rating, on: entry.reviewedAt, seed: seed, calendar: calendar)
                entry.intervalAfter = state.intervalDays
            }
            word.srs = state
        } else {
            guard (word.lastReviewedAt ?? .distantPast) < date else { return false }
            apply(value, to: word, at: date, logID: rating.id, context: context, save: false, calendar: calendar)
            if value == .easy {
                WordLibrary.setMastered(word, true, context: context, save: false)
            }
        }
        return true
    }
}
