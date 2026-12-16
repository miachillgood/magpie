import Foundation
import CoreGraphics
import SwiftData
import Testing
@testable import SnapLingo

@MainActor struct RecordTests {
    private func container() throws -> ModelContainer {
        try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }
    private func suggestion(_ phrase: String) -> ExpressionSuggestion {
        ExpressionSuggestion(phrase: phrase, meaning: "杯垫", example: "Use a coaster.", translation: "使用杯垫。", note: "", scene: "housing")
    }
    @Test func expressionHasMeaningAndExampleReadyForStudy() throws {
        let db = try container()
        _ = try RecordLibrary.collect([suggestion("coaster")], recordID: UUID(), input: "杯垫", source: "text", container: db)
        let word = try #require(ModelContext(db).fetch(FetchDescriptor<VocabWord>()).first)
        #expect(word.explanationStatus == .ready)
        #expect(word.explanation == "杯垫" && word.meaning == "杯垫")
        #expect(word.exampleSentence == "Use a coaster.")
        #expect(word.exampleTranslation == "使用杯垫。")
    }

    @Test func repeatedCollectionsMergeAndUndoOnlyLastBatch() throws {
        let db = try container(), id = UUID()
        _ = try RecordLibrary.collect([suggestion("coaster")], recordID: id, input: "杯垫和杯套", source: "speech", container: db)
        let second = try RecordLibrary.collect([suggestion("cup sleeve")], recordID: id, input: "杯垫和杯套", source: "speech", container: db)
        let check = ModelContext(db)
        #expect(try check.fetch(FetchDescriptor<LearningRecord>()).count == 1)
        #expect(try check.fetch(FetchDescriptor<VocabWord>()).count == 2)
        try RecordLibrary.undo(second, container: db)
        let after = ModelContext(db)
        #expect(try after.fetch(FetchDescriptor<VocabWord>()).map(\.word) == ["coaster"])
        #expect(try after.fetch(FetchDescriptor<LearningRecord>()).first?.words.count == 1)
    }
    @Test func existingWordAndManualCategorySurviveUndo() throws {
        let db = try container(), context = db.mainContext
        let word = VocabWord(word: "coaster", gloss: "原释义")
        word.categoryOverrideRaw = "restaurant"; word.repetitions = 10
        context.insert(word); try context.save()
        let receipt = try RecordLibrary.collect([suggestion("COASTER")], recordID: UUID(), input: "杯垫", source: "text", container: db)
        #expect(receipt.createdIDs.isEmpty)
        try RecordLibrary.undo(receipt, container: db)
        let words = try ModelContext(db).fetch(FetchDescriptor<VocabWord>())
        #expect(words.count == 1 && words.first?.gloss == "原释义")
        #expect(words.first?.repetitions == 10)
        #expect(words.first.map(SceneType.of) == .restaurant)
    }
    @Test func newWordWithAnotherReferenceSurvivesUndo() throws {
        let db = try container()
        let receipt = try RecordLibrary.collect([suggestion("coaster")], recordID: UUID(), input: "杯垫", source: "text", container: db)
        _ = try RecordLibrary.collect([suggestion("coaster")], recordID: UUID(), input: "再见杯垫", source: "text", container: db)
        try RecordLibrary.undo(receipt, container: db)
        #expect(try ModelContext(db).fetchCount(FetchDescriptor<VocabWord>()) == 1)
    }
    @Test func reviewedNewWordSurvivesUndo() throws {
        let db = try container()
        let receipt = try RecordLibrary.collect([suggestion("coaster")], recordID: UUID(), input: "杯垫", source: "text", container: db)
        let context = ModelContext(db), id = try #require(receipt.createdIDs.first)
        context.insert(ReviewLog(wordID: id, word: "coaster", rating: .good, wasNew: true, intervalAfter: 1)); try context.save()
        try RecordLibrary.undo(receipt, container: db)
        #expect(try ModelContext(db).fetchCount(FetchDescriptor<VocabWord>()) == 1)
    }
    @Test func photoDeletionKeepsWordsAndCategoryPrecedence() throws {
        let db = try container(), context = db.mainContext
        let scan = Scan(), word = VocabWord(word: "coaster")
        context.insert(scan); context.insert(word); scan.scene = .restaurant; scan.words.append(word)
        #expect(SceneType.of(word) == .restaurant)
        word.automaticCategoryRaw = "housing"; #expect(SceneType.of(word) == .restaurant)
        word.categoryOverrideRaw = "shopping"; #expect(SceneType.of(word) == .shopping)
        try context.save(); try WordLibrary.delete(scan, context: context)
        #expect(try context.fetchCount(FetchDescriptor<VocabWord>()) == 1)
        let after = ModelContext(db)
        let remaining = try #require(after.fetch(FetchDescriptor<VocabWord>()).first)
        #expect(SceneType.of(remaining) == .shopping)
    }
    @Test func importHasOneRecordAndPreservesFolder() throws {
        let db = try container()
        let context = db.mainContext
        let words = [VocabWord(word: "coaster"), VocabWord(word: "receipt")]
        let folder = WordFolder(name: "Cafe")
        context.insert(folder)
        for word in words { context.insert(word) }
        folder.words = words
        let record = try #require(RecordLibrary.recordImport(title: "Cafe", source: "cafe.csv", words: words + [words[0]], createdIDs: [words[1].id], folder: folder, in: context))
        try context.save()
        #expect(record.newCount == 1 && record.existingCount == 1)
        #expect(record.folderID == folder.id && record.words.count == 2)
        try RecordLibrary.remove(id: record.id, container: db)
        let after = ModelContext(db)
        #expect(try after.fetchCount(FetchDescriptor<LearningRecord>()) == 0)
        #expect(try after.fetch(FetchDescriptor<WordFolder>()).first?.words.count == 2)
        #expect(try context.fetchCount(FetchDescriptor<VocabWord>()) == 2)
    }
    @Test func fastStrokeCrossesMiddleCardsWithoutSelectingOutside() {
        let card = CGRect(x: 10, y: 100, width: 150, height: 60)
        #expect(StrokeSelection.intersects(from: CGPoint(x: 50,y: 0), to: CGPoint(x: 50,y: 300), rect: card))
        #expect(!StrokeSelection.intersects(from: CGPoint(x: 200,y: 0), to: CGPoint(x: 200,y: 300), rect: card))
        #expect(StrokeSelection.intersects(from: CGPoint(x: 50,y: 120), to: CGPoint(x: 50,y: 120), rect: card))
    }
}
