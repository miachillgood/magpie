//
//  ReviewTests.swift
//  SnapLingoTests
//

import Foundation
import SwiftData
import Testing
@testable import SnapLingo

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Pacific/Auckland")!
    calendar.firstWeekday = 2
    return calendar
}()

/// 2026 年 9 月：1 号是周二，28 号是周一
private func date(_ day: Int, hour: Int = 10, month: Int = 9) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
}

private struct Word: PlannableWord {
    var id = UUID()
    var state: WordState
    var excludedFromReview = false
    var dueDate: Date
    var addedAt = Date()
    var difficulty = 5.0
}

// MARK: - 最近两周 / 整月

@MainActor
struct ReviewDaysTests {
    @Test func recentDaysEndOnTodayAndCountUniqueWords() {
        let shared = UUID()
        let captures = [
            CaptureRecord(date: date(26, hour: 9), wordIDs: [shared, UUID(), UUID()]),
            CaptureRecord(date: date(26, hour: 18), wordIDs: [shared, UUID()]),
            CaptureRecord(date: date(20), wordIDs: [UUID()])
        ]
        let days = ReviewDays.recent(count: 14, endingAt: date(28, hour: 21), captures: captures, reviewDates: [date(27), date(27, hour: 22)], calendar: calendar)

        #expect(days.count == 14)
        #expect(days.first?.date == calendar.startOfDay(for: date(15)))
        #expect(days.last?.date == calendar.startOfDay(for: date(28)))

        let sixth = days.first { $0.date == calendar.startOfDay(for: date(26)) }
        #expect(sixth?.scanCount == 2)
        #expect(sixth?.wordCount == 4)
        #expect(days.first { $0.date == calendar.startOfDay(for: date(27)) }?.reviewCount == 2)
        #expect(days.first { $0.date == calendar.startOfDay(for: date(21)) }?.hasCaptures == false)
    }

    @Test func shadeGrowsWithWordCountNotScanCount() {
        func day(_ words: Int, scans: Int = 1) -> ReviewDay {
            ReviewDay(date: date(1), scanCount: scans, wordCount: words, reviewCount: 0)
        }
        #expect(ReviewDay(date: date(1), scanCount: 0, wordCount: 0, reviewCount: 3).shade == 0)
        #expect(day(2).shade == 1)
        #expect(day(5, scans: 3).shade == 2)
        #expect(day(12).shade == 3)
    }

    @Test func ringUsesLivePlanAndHistoricalSnapshots() {
        let log = ReviewLog(wordID: UUID(), word: "bus", rating: .good, wasNew: false, intervalAfter: 2, reviewedAt: date(27))
        log.dayProgress = 0.5
        let plan = DailyPlan(reviewIDs: [], newIDs: [], reviewsDone: 0, newDone: 1)
        let progress = ReviewDays.progressByDay(logs: [log], todayPlan: plan, now: date(28), calendar: calendar)
        let days = ReviewDays.recent(count: 3, endingAt: date(28), progress: progress, captures: [],
                                    reviewDates: [date(26), date(27), date(28)], calendar: calendar)
        #expect(days[0].planProgress == nil)
        #expect(days[1].planProgress == 0.5)
        #expect(days[2].planProgress == 1)
        #expect(days.allSatisfy { $0.canOpen })
        let partial = DailyPlan(reviewIDs: [UUID(), UUID()], newIDs: [UUID()], reviewsDone: 1, newDone: 0)
        #expect(partial.overallProgress == 0.25)
        #expect(DailyPlan.empty.overallProgress == 0)
    }

    @Test func monthHasEveryDayAndMondayFirstBlanks() {
        let days = ReviewDays.month(containing: date(15), captures: [], reviewDates: [], calendar: calendar)
        #expect(days.count == 30)
        #expect(days.first?.date == calendar.startOfDay(for: date(1)))
        // 9 月 1 日是周二，周一开头的日历前面空 1 格
        #expect(ReviewDays.leadingBlanks(forMonthContaining: date(15), calendar: calendar) == 1)
    }
}

// MARK: - 能不能学

@MainActor
struct StudyableTests {
    private let today = calendar.startOfDay(for: date(28))

    @Test func newAndDueWordsAreStudyable() {
        #expect(Word(state: .new, dueDate: date(30)).isStudyable(today: today))
        #expect(Word(state: .learning, dueDate: date(27)).isStudyable(today: today))
        #expect(Word(state: .learning, dueDate: date(27)).isDue(today: today))
    }

    @Test func notDueOrExcludedWordsAreNot() {
        #expect(!Word(state: .learning, dueDate: date(30)).isStudyable(today: today))
        #expect(!Word(state: .mastered, excludedFromReview: true, dueDate: date(1)).isStudyable(today: today))
        #expect(!Word(state: .new, dueDate: date(1)).isDue(today: today))
    }
}

// MARK: - 以后的日子怎么叫

@MainActor
struct UpcomingNameTests {
    @Test func namesTheNextFewDays() {
        let now = date(28, hour: 20)
        #expect(HomeDates.upcomingName(for: date(29), now: now, calendar: calendar, locale: Locale(identifier: "zh-Hans")) == "明天")
        #expect(HomeDates.upcomingName(for: date(30), now: now, calendar: calendar, locale: Locale(identifier: "zh-Hans")) == "后天")
        #expect(HomeDates.upcomingName(for: date(1, month: 10), now: now, calendar: calendar, locale: Locale(identifier: "zh-Hans")) == "周四")
        #expect(HomeDates.upcomingName(for: date(8, month: 10), now: now, calendar: calendar, locale: Locale(identifier: "zh-Hans")) == "10月8日")
    }
}

@MainActor
struct RatingUndoTests {
    @Test func undoRestoresWordLogAndCard() throws {
        let container = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let word = VocabWord(word: "gluten free")
        context.insert(word)
        let other = VocabWord(word: "bond")
        context.insert(other)
        try context.save()
        let scoreBefore = UserSettings.current(in: context).levelScore

        let session = StudySession(scope: .today(extraNew: 0), reviews: [], news: [word, other])
        session.revealed = true
        session.rate(.easy, context: context)

        #expect(!word.excludedFromReview)
        #expect(word.intervalDays > 0)
        #expect(session.pendingUndo != nil)
        #expect(session.current?.word.id == other.id)
        #expect(try context.fetchCount(FetchDescriptor<ReviewLog>()) == 1)

        session.undoLast(context: context)

        #expect(!word.excludedFromReview)
        #expect(word.state == .new)
        #expect(word.introducedAt == nil)
        #expect(session.current?.word.id == word.id)
        #expect(session.completedCount == 0)
        #expect(session.pendingUndo == nil)
        #expect(try context.fetchCount(FetchDescriptor<ReviewLog>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<WordFamiliarity>()) == 0)
        #expect(UserSettings.current(in: context).levelScore == scoreBefore)
    }

    @Test func undoOnFinalCardReturnsToTheSameWord() throws {
        let container = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let word = VocabWord(word: "bond")
        context.insert(word)
        let session = StudySession(scope: .today(extraNew: 0), reviews: [], news: [word])
        session.rate(.good, context: context)
        #expect(session.isFinished)
        session.undoLast(context: context)
        #expect(session.current?.word.id == word.id)
        #expect(session.ratingCount == 0)
        #expect(try context.fetchCount(FetchDescriptor<ReviewLog>()) == 0)
    }

    @Test func undoRemovesOnlyTheNewRetryAndRestoresTheMiss() throws {
        let db = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = db.mainContext
        let word = VocabWord(word: "bond")
        context.insert(word)
        let session = StudySession(scope: .words([word.id]), reviews: [], news: [word])
        session.rate(.again, context: context)
        session.undoLast(context: context)
        #expect(session.queue.count == 1)
        #expect(session.completedCount == 0)
        #expect(word.mistakeAt == nil)
        session.rate(.again, context: context)
        let firstMiss = word.mistakeAt
        let scheduled = word.srs
        session.rate(.again, context: context)
        session.undoLast(context: context)
        #expect(session.queue.count == 2)
        #expect(session.current?.attempt == 1)
        session.rate(.easy, context: context)
        #expect(session.isFinished)
        session.undoLast(context: context)
        #expect(session.current?.attempt == 1)
        #expect(!session.isFinished)
        #expect(session.completedCount == 1)
        #expect(word.mistakeAt == firstMiss)
        #expect(word.srs == scheduled)
        #expect(try context.fetchCount(FetchDescriptor<ReviewLog>()) == 1)

        let practice = StudySession(scope: .words([word.id]), reviews: [], news: [], practice: [word])
        practice.rate(.easy, context: context)
        #expect(!word.excludedFromReview)
        practice.undoLast(context: context)
        #expect(word.mistakeAt == firstMiss)
        #expect(word.srs == scheduled)
        #expect(try context.fetchCount(FetchDescriptor<ReviewLog>()) == 1)
    }
}

@MainActor
struct WatchSyncTests {
    @Test func snapshotPutsReviewsBeforeNewWords() throws {
        let container = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let review = VocabWord(word: "receipt", gloss: "收据")
        review.state = .learning
        let fresh = VocabWord(word: "oat", gloss: "燕麦")
        [review, fresh].forEach(context.insert)
        let plan = DailyPlan(reviewIDs: [review.id], newIDs: [fresh.id], reviewsDone: 0, newDone: 0)

        let snapshot = WatchBridge.snapshot(plan: plan, words: [fresh, review], accent: "en-GB")

        #expect(snapshot.cards.map(\.word) == ["receipt", "oat"])
        #expect(snapshot.cards.map(\.isNew) == [false, true])
        #expect(snapshot.cards[1].meaning == "燕麦")
        #expect(snapshot.accent == "en-GB")
        #expect(snapshot.isCurrent())
        // 能编码成 Data 发出去，再原样解回来
        #expect(WatchSync.decode(WatchSnapshot.self, from: WatchSync.encode(snapshot)) == snapshot)
    }

    @Test func watchRatingIsRecordedOnceAndOnlyOncePerDay() throws {
        let container = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let word = VocabWord(word: "oat")
        context.insert(word)
        let rating = WatchRating(id: UUID(), wordID: word.id, ratingRaw: ReviewRating.good.rawValue, reviewedAt: Date())

        #expect(ReviewApplier.apply(rating, context: context))
        #expect(word.state != .new)
        #expect(word.introducedAt == rating.reviewedAt)
        let logs = try context.fetch(FetchDescriptor<ReviewLog>())
        #expect(logs.map(\.id) == [rating.id])
        #expect(logs.first?.wasNew == true)

        // 同一条又送到一次：不再记
        #expect(!ReviewApplier.apply(rating, context: context))
        // 同一天又评了一次（比如手机上先评过）：今天第一次的才算
        let again = WatchRating(id: UUID(), wordID: word.id, ratingRaw: ReviewRating.again.rawValue, reviewedAt: Date())
        #expect(!ReviewApplier.apply(again, context: context))
        #expect(try context.fetchCount(FetchDescriptor<ReviewLog>()) == 1)
        #expect(word.mistakeAt == nil)
    }
}

@MainActor
struct WatchMasteryTests {
    @Test func swipingUpOnTheWatchTakesTheWordOutOfReview() throws {
        let container = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let word = VocabWord(word: "receipt")
        context.insert(word)

        let rating = WatchRating(id: UUID(), wordID: word.id, ratingRaw: ReviewRating.easy.rawValue, reviewedAt: Date())
        #expect(ReviewApplier.apply(rating, context: context))

        #expect(word.excludedFromReview)
        #expect(word.state == .mastered)
        let logs = try context.fetch(FetchDescriptor<ReviewLog>())
        #expect(logs.map(\.rating) == [.easy])
    }
}

@MainActor
struct RoundProgressTests {
    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @Test func missedWordIsNotRelearnedUntilItIsAnsweredCorrectly() throws {
        let db = try makeContainer()
        let context = db.mainContext
        let word = VocabWord(word: "detour")
        context.insert(word)
        let session = StudySession(scope: .today(extraNew: 0), reviews: [], news: [word])
        session.rate(.again, context: context)
        let due = word.dueDate
        #expect(session.isRetrying)
        #expect(session.progress == 0)
        #expect(session.retriesRemaining == 1)
        #expect(session.recoveredIDs.isEmpty)
        session.rate(.again, context: context)
        #expect(session.progress < 1)
        session.rate(.good, context: context)
        #expect(session.isFinished && session.progress == 1)
        #expect(session.rememberedCount == 0)
        #expect(session.recoveredIDs == [word.id])
        #expect(session.needsPracticeCount == 0)
        #expect(word.mistakeAt == nil)
        #expect(word.dueDate == due)
        #expect(try context.fetchCount(FetchDescriptor<ReviewLog>()) == 1)
    }

    @Test func finishFirstPassBeforeRetriesAndKeepFailuresSeparate() throws {
        let db = try makeContainer()
        let context = db.mainContext
        let words = (0..<7).map { VocabWord(word: "word\($0)") }
        words.forEach(context.insert)
        let session = StudySession(scope: .today(extraNew: 0), reviews: [], news: words)
        for index in words.indices {
            #expect(session.current?.word.id == words[index].id)
            #expect(!session.isRetrying)
            session.rate(index < 2 ? .again : .good, context: context)
        }
        #expect(session.retriesRemaining == 2)
        session.rate(.good, context: context)
        #expect(session.retriesRemaining == 1)
        #expect(session.progress == 0.5)
        session.rate(.again, context: context)
        session.rate(.again, context: context)
        #expect(session.isFinished)
        #expect(session.rememberedCount == 5)
        #expect(session.recoveredIDs == [words[0].id])
        #expect(session.needsPracticeCount == 1)
        #expect(words[1].mistakeAt != nil)
        #expect(try context.fetchCount(FetchDescriptor<ReviewLog>()) == 7)
    }

    @Test func undoRetryRestoresOutstandingWord() throws {
        let db = try makeContainer()
        let context = db.mainContext
        let word = VocabWord(word: "lease")
        context.insert(word)
        let session = StudySession(scope: .words([word.id]), reviews: [], news: [word])
        session.rate(.again, context: context)
        session.rate(.easy, context: context)
        #expect(session.recoveredIDs == [word.id])
        session.undoLast(context: context)
        #expect(session.recoveredIDs.isEmpty)
        #expect(session.isRetrying)
        #expect(session.retriesRemaining == 1)
        #expect(word.mistakeAt != nil)
    }

    @Test func reviewOnlyDateIncludesTheWordsOnceWithoutCreatingMoreLogs() throws {
        let db = try makeContainer()
        let context = db.mainContext
        let word = VocabWord(word: "platform")
        word.state = .learning
        word.dueDate = Date().addingTimeInterval(86400 * 5)
        context.insert(word)
        let day = Date().addingTimeInterval(-86400 * 2)
        for _ in 0..<2 {
            context.insert(ReviewLog(wordID: word.id, word: word.word, rating: .good, wasNew: false, intervalAfter: 7, reviewedAt: day))
        }
        try context.save()
        let session = StudySession.make(scope: .day(day), context: context)
        #expect(session.initialCount == 1)
        #expect(session.current?.isPractice == true)
        session.rate(.good, context: context)
        #expect(session.rememberedCount == 1)
        #expect(try context.fetchCount(FetchDescriptor<ReviewLog>()) == 2)
    }
}
