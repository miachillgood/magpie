import Foundation
import SwiftData
import Testing
@testable import SnapLingo

@MainActor
struct WatchReliabilityTests {
    private func library() throws -> ModelContainer {
        try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func event(_ id: UUID, _ value: ReviewRating, at date: Date = Date()) -> WatchEvent {
        .rating(WatchRating(id: UUID(), wordID: id, ratingRaw: value.rawValue, reviewedAt: date))
    }

    private func phrase() -> WatchEvent {
        let value = Phrasing(text: "Could I have less ice?", tone: .polite, translation: "可以少冰吗？", note: "")
        return .phrase(WatchPhrase(id: UUID(), phrasing: value, situation: "少冰", savedAt: Date()))
    }

    @Test func diskRestoresQueueUntilMatchingReceipt() throws {
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "cache")
        var disk = WatchDisk(url: url)
        let review = event(UUID(), .again)
        let save = phrase()
        var cache = disk.cache
        cache.queue(review)
        cache.queue(save)
        cache.queue(review)
        try disk.commit(cache)
        var restarted = WatchDisk(url: url)
        #expect(restarted.cache.pending == [review, save])
        #expect(restarted.cache.done.count == 1)
        cache = restarted.cache
        cache.acknowledge(save.id)
        cache.acknowledge(save.id)
        cache.acknowledge(UUID())
        try restarted.commit(cache)
        #expect(WatchDisk(url: url).cache.pending == [review])
        for event in [review, save] {
            let data = try #require(event.wireData)
            #expect(WatchEvent(payload: [data.key: data.data]) == event)
        }
    }

    @Test func unreadableFileAndFailedWriteNeverLoseState() throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let bytes = Data("bad".utf8)
        try bytes.write(to: url)
        var disk = WatchDisk(url: url)
        #expect(disk.unreadable)
        #expect(throws: (any Error).self) { try disk.commit(WatchCache()) }
        #expect(try Data(contentsOf: url) == bytes)
        var blocked = WatchDisk(url: url.appending(path: "no-dir"))
        var next = WatchCache()
        next.queue(event(UUID(), .good))
        #expect(throws: (any Error).self) { try blocked.commit(next) }
        #expect(blocked.cache.pending.isEmpty)
    }

    @Test func masterUndoDayChangeAndOldDeck() throws {
        let today = Date()
        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: today))
        let card = WatchCard(id: UUID(), word: "oat", phonetic: "", meaning: "燕麦", example: "", exampleTranslation: "", isNew: true)
        let daily = WatchSnapshot(day: today, cards: [card], accent: "en-US")
        var cache = WatchCache(snapshot: daily)
        #expect(cache.remaining(on: tomorrow).isEmpty)
        var folder = daily
        folder.createdAt = today
        folder.folderID = UUID()
        let accepted = cache.apply(folder)
        #expect(accepted)
        let legacy = !cache.apply(daily)
        #expect(legacy)
        var older = folder
        older.createdAt = today.addingTimeInterval(-60)
        let stale = !cache.apply(older)
        #expect(stale)
        let mastery = event(card.id, .easy, at: today)
        cache.queue(mastery)
        #expect(cache.remaining(on: today).isEmpty)
        #expect(cache.remaining(on: tomorrow) == [card])
        let undone = cache.cancelMastery(mastery.id, restoreCard: true)
        #expect(undone)
        #expect(cache.remaining(on: today) == [card])
        #expect(cache.pending.isEmpty)
    }

    @Test func folderPriorityLimitAndPayloadBudget() throws {
        let container = try library()
        let context = container.mainContext
        let folder = WordFolder(name: "Cafe")
        context.insert(folder)
        let words = (0..<57).map { VocabWord(word: "word\($0)") }
        for word in words { context.insert(word) }
        words[0].excludedFromReview = true
        words[1].lastReviewedAt = Date()
        words[2].state = .learning
        words[2].dueDate = .distantPast
        words[3].state = .learning
        words[3].dueDate = .distantFuture
        folder.words = words
        let deck = WatchBridge.snapshot(plan: .empty, words: [], accent: "en-US", folder: folder)
        #expect(deck.cards.count == 50)
        #expect(deck.cards.first?.id == words[2].id)
        #expect(deck.folderID == folder.id)
        #expect(!deck.cards.contains { [words[0].id, words[1].id, words[3].id].contains($0.id) })
        for word in words { word.gloss = String(repeating: "例", count: 5000) }
        let large = WatchBridge.snapshot(plan: .empty, words: [], accent: "en-US", folder: folder)
        #expect(!large.cards.isEmpty && large.cards.count < 50)
        #expect(try JSONEncoder().encode(large).count < WatchSync.byteLimit)
    }

    @Test func duplicateSaveDoesNotRestoreDeletedPhraseOrWipedLibrary() throws {
        let container = try library()
        let context = container.mainContext
        let save = phrase()
        #expect(try WatchEventImporter.apply(save, context: context))
        #expect(try !WatchEventImporter.apply(save, context: ModelContext(container)))
        let word = try #require(context.fetch(FetchDescriptor<VocabWord>()).first)
        context.delete(word)
        try context.save()
        #expect(try !WatchEventImporter.apply(save, context: context))
        #expect(try context.fetchCount(FetchDescriptor<VocabWord>()) == 0)
        let delayed = phrase()
        try WordLibrary.wipeAll(context)
        let fresh = ModelContext(container)
        #expect(try !WatchEventImporter.apply(delayed, context: fresh))
        #expect(try fresh.fetchCount(FetchDescriptor<VocabWord>()) == 0)
        #expect(try WatchEventImporter.apply(phrase(), context: fresh))
    }

    @Test func lateReviewReplaysInDateOrderOnlyOnce() throws {
        let id = UUID()
        let today = Date()
        let yesterday = try #require(Calendar.current.date(byAdding: .day, value: -1, to: today))
        let early = event(id, .again, at: yesterday)
        let late = event(id, .good, at: today)
        func replay(_ events: [WatchEvent]) throws -> SRSState {
            let container = try library()
            let context = container.mainContext
            let word = VocabWord(word: "cafe")
            word.id = id
            context.insert(word)
            for e in events { #expect(try WatchEventImporter.apply(e, context: context)) }
            #expect(try !WatchEventImporter.apply(event(id, .again, at: yesterday), context: context))
            #expect(try !WatchEventImporter.apply(early, context: context))
            let logs = try context.fetch(FetchDescriptor<ReviewLog>(sortBy: [SortDescriptor(\.reviewedAt)]))
            #expect(logs.map(\.id) == [early.id, late.id])
            #expect(logs.map(\.wasNew) == [true, false])
            #expect(word.introducedAt == yesterday)
            #expect(word.lastReviewedAt == today)
            #expect(word.mistakeAt == nil)
            return word.srs
        }
        let inOrder = try replay([early, late])
        #expect(try replay([late, early]) == inOrder)
    }

    @Test func phoneSessionAlreadyOpenWhenWatchScores() throws {
        let container = try library()
        let context = container.mainContext
        let word = VocabWord(word: "open")
        context.insert(word)
        let session = StudySession(scope: .today(extraNew: 0), reviews: [], news: [word])
        #expect(try WatchEventImporter.apply(event(word.id, .good), context: context))
        let state = word.srs
        session.rate(.again, context: context)
        #expect(word.srs == state)
        session.undoLast(context: context)
        #expect(word.srs == state)
        #expect(try context.fetchCount(FetchDescriptor<ReviewLog>()) == 1)
    }

    @Test func phoneWinsSameDayAndUndoKeepsLateWatchHistory() throws {
        let container = try library()
        let context = container.mainContext
        let word = VocabWord(word: "tea")
        context.insert(word)
        let session = StudySession(scope: .today(extraNew: 0), reviews: [], news: [word])
        session.rate(.good, context: context)
        let original = word.srs
        #expect(try !WatchEventImporter.apply(event(word.id, .easy), context: context))
        #expect(!word.excludedFromReview)
        #expect(word.srs == original)
        let yesterday = try #require(Calendar.current.date(byAdding: .day, value: -1, to: Date()))
        let earlier = event(word.id, .good, at: yesterday)
        #expect(try WatchEventImporter.apply(earlier, context: context))
        session.undoLast(context: context)
        #expect(word.lastReviewedAt == yesterday)
        #expect(word.introducedAt == yesterday)
        #expect(try context.fetch(FetchDescriptor<ReviewLog>()).map(\.id) == [earlier.id])
    }

    @Test func deletedAndExcludedWordsStayOutOfReview() throws {
        let container = try library()
        let context = container.mainContext
        let word = VocabWord(word: "toast")
        context.insert(word)
        word.excludedFromReview = true
        #expect(try !WatchEventImporter.apply(event(word.id, .again), context: context))
        #expect(try !WatchEventImporter.apply(event(UUID(), .good), context: context))
        #expect(try context.fetchCount(FetchDescriptor<ReviewLog>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<WatchSyncReceipt>()) == 2)
    }
}
