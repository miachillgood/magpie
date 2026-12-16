import Foundation
import SwiftData
import Testing
@testable import SnapLingo

@MainActor struct LibrarySafetyTests {
    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @Test func unreadableStoreDoesNotCauseAReset() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "SnapLingo-v2.store")
        let old = directory.appending(path: "default.store")
        let bytes = Data(repeating: 0xA5, count: 8192)
        try bytes.write(to: file)
        try bytes.write(to: old)
        #expect(throws: (any Error).self) { try SnapLingoApp.openLibrary(in: directory) }
        #expect(try Data(contentsOf: file) == bytes)
        #expect(try Data(contentsOf: old) == bytes)
    }

    @Test func deletingLastPhotoPreservesProgressFolderAndHistory() throws {
        let db = try makeContainer(), context = db.mainContext
        let word = VocabWord(word: "coaster"), scan = Scan(), folder = WordFolder(name: "Cafe")
        context.insert(word)
        context.insert(scan)
        context.insert(folder)
        word.repetitions = 9
        word.intervalDays = 35
        scan.scene = .restaurant
        folder.words = [word]
        scan.words = [word]
        context.insert(ReviewLog(wordID: word.id, word: word.word, rating: .good, wasNew: false, intervalAfter: 35))
        try WordLibrary.delete(scan, context: context)
        let after = ModelContext(db)
        #expect(try after.fetchCount(FetchDescriptor<Scan>()) == 0)
        let kept = try #require(after.fetch(FetchDescriptor<VocabWord>()).first)
        #expect(kept.scans.isEmpty && kept.folders.first?.name == "Cafe")
        #expect(kept.repetitions == 9 && kept.intervalDays == 35)
        #expect(SceneType.of(kept) == .restaurant)
        #expect(try after.fetch(FetchDescriptor<ReviewLog>()).first?.wordID == kept.id)
    }

    @Test func dayPracticeIncludesAllSourcesOnce() throws {
        let db = try makeContainer(), context = db.mainContext
        let scan = Scan(), expression = LearningRecord(kind: "expression", title: "cafe")
        let words = ["coaster", "sleeve", "stirrer"].map { VocabWord(word: $0) }
        for word in words { context.insert(word) }
        context.insert(scan)
        context.insert(expression)
        scan.words = [words[0]]
        expression.words = [words[0], words[1]]
        let imported = try #require(RecordLibrary.recordImport(title: "Cafe", source: "words.csv",
            words: [words[1], words[2]], createdIDs: [words[2].id], folder: nil, in: context))
        try context.save()
        let group = DayGroup(day: scan.createdAt, scans: [scan], records: [expression, imported])
        #expect(group.wordCount == 3)
        let session = StudySession.make(scope: .day(scan.createdAt), context: context)
        #expect(session.queue.count == 3)
        #expect(Set(session.queue.map(\.word.id)) == Set(words.map(\.id)))
    }

    @Test func explicitWipeKeepsSettingsAndClearsAllLearningData() throws {
        let db = try makeContainer(), context = db.mainContext
        UserSettings.current(in: context).newWordsPerDay = 13
        let folder = WordFolder(name: "Cafe"), word = VocabWord(word: "receipt"), scan = Scan()
        context.insert(folder)
        context.insert(word)
        context.insert(scan)
        folder.words = [word]
        scan.words = [word]
        context.insert(WordFamiliarity(normalizedForm: word.word, confidence: 0.9, source: .review))
        context.insert(ReviewLog(wordID: word.id, word: word.word, rating: .easy, wasNew: true, intervalAfter: 5))
        RecordLibrary.recordImport(title: "Cafe", source: "words.csv", words: [word], createdIDs: [], folder: folder, in: context)
        try context.save()
        try WordLibrary.wipeAll(context)
        let after = ModelContext(db)
        #expect(try after.fetchCount(FetchDescriptor<LearningRecord>()) == 0)
        #expect(try after.fetchCount(FetchDescriptor<VocabWord>()) == 0)
        #expect(try after.fetchCount(FetchDescriptor<WordFolder>()) == 0)
        #expect(try after.fetchCount(FetchDescriptor<Scan>()) == 0)
        #expect(try after.fetchCount(FetchDescriptor<ReviewLog>()) == 0)
        #expect(try after.fetchCount(FetchDescriptor<WordFamiliarity>()) == 0)
        #expect(try after.fetch(FetchDescriptor<UserSettings>()).first?.newWordsPerDay == 13)
    }

    #if DEBUG
    @Test func previewWritesDisappearOnRelaunch() throws {
        let preview = try SnapLingoApp.previewLibrary()
        let word = VocabWord(word: UUID().uuidString)
        preview.mainContext.insert(word)
        try preview.mainContext.save()
        let second = try SnapLingoApp.previewLibrary()
        let snapshot = try second.mainContext.fetch(FetchDescriptor<VocabWord>())
        #expect(!snapshot.contains { $0.id == word.id })
    }
    #endif
}
