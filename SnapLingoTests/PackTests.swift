import Foundation
import SwiftData
import Testing
@testable import SnapLingo

@MainActor struct PackTests {
    @Test func csvRoundTripPreservesQuotedMultilineText() throws {
        let rows = [ExportRow(word: "on the side", partOfSpeech: "phr.", meaning: "另外放，单独放", example: "Say \"please\",\nthen smile.", exampleTranslation: "请单独放。", scene: "", addedAt: Date())]
        let pack = try PackParser.parse("\u{FEFF}" + WordExport.csv(rows), title: "Cafe")
        #expect(pack.words.count == 1)
        #expect(pack.words[0].example == rows[0].example)
        #expect(pack.words[0].meaning == rows[0].meaning)
        #expect(pack.words[0].translation == rows[0].exampleTranslation)
    }
    @Test func pasteTabsDuplicatesAndBlankLines() throws {
        let pack = try PackParser.parse("\ncoaster\t杯垫\nCOASTER\t重复\nreceipt\t小票\n", title: "Cafe")
        #expect(pack.words.map(\.word) == ["coaster", "receipt"])
    }
    @Test func malformedCSVAndUnknownVersionsFail() throws {
        #expect(throws: (any Error).self) { try PackParser.parse("word,meaning\n\"unclosed", title: "Test") }
        #expect(throws: (any Error).self) { try WordPack(version: 2, title: "Test", words: [PackWord(word: "hello")]).validated() }
        #expect(throws: (any Error).self) { try PackParser.parse("", title: "Test") }
    }
    @Test func fileRoundTripExcludesLearningAndLocationData() throws {
        let word = VocabWord(word: "coaster", gloss: "杯垫")
        word.repetitions = 12; word.contextSnippet = "private context"
        let data = try JSONEncoder().encode(PackLibrary.export(title: "Cafe", words: [word]))
        let result = try PackParser.read(data, name: "Cafe.magpie")
        #expect(result.words.first?.meaning == "杯垫")
        let json = String(decoding: data, as: UTF8.self)
        #expect(!json.contains("repetitions"))
        #expect(!json.contains("private context"))
    }
    @Test func importingExistingWordPreservesReviewAndMeaning() throws {
        let container = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let word = VocabWord(word: "coaster", gloss: "我写的释义")
        word.repetitions = 17; word.stability = 42; word.state = .mastered
        context.insert(word); try context.save()
        let pack = WordPack(title: "Cafe", words: [PackWord(word: "COASTER", meaning: "别人的释义"), PackWord(word: "receipt", meaning: "小票")])
        #expect(try PackLibrary.add(pack, selection: [0, 1], container: container) == 2)
        let check = ModelContext(container)
        let words = try check.fetch(FetchDescriptor<VocabWord>())
        #expect(words.count == 2)
        let existing = try #require(words.first { $0.normalizedForm == "coaster" })
        #expect(existing.gloss == "我写的释义")
        #expect(existing.repetitions == 17 && existing.stability == 42 && existing.state == .mastered)
        #expect(try check.fetch(FetchDescriptor<WordFolder>()).first?.words.count == 2)
    }
    @Test func bookmarkDoesNotCreateReviewWordsAndSelectedImportOnly() throws {
        let container = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let pack = WordPack(title: "Test", words: [PackWord(word: "one"), PackWord(word: "two")])
        context.insert(try SavedWordPack(pack: pack)); try context.save()
        #expect(try context.fetchCount(FetchDescriptor<VocabWord>()) == 0)
        try PackLibrary.add(pack, selection: [1], container: container)
        let words = try ModelContext(container).fetch(FetchDescriptor<VocabWord>())
        #expect(words.map(\.word) == ["two"])
        #expect(words.first?.explanationStatus == .ready)
    }
    @Test func deletingPhotoPreservesWordSavedInFolder() throws {
        let container = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let scan = Scan(), word = VocabWord(word: "coaster")
        let folder = WordFolder(name: "Cafe")
        context.insert(scan); context.insert(word); context.insert(folder)
        scan.words.append(word); folder.words.append(word)
        try context.save()
        try WordLibrary.delete(scan, context: context)
        #expect(try context.fetchCount(FetchDescriptor<VocabWord>()) == 1)
        #expect(folder.words.first?.word == "coaster")
    }
    @Test func duplicateImportDoesNotLeaveEmptyFolder() throws {
        let container = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let pack = WordPack(title: "Test", words: [PackWord(word: "one")])
        #expect(throws: (any Error).self) { try PackLibrary.add(pack, selection: [], container: container) }
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<WordFolder>()) == 0)
    }

    @Test func plainTextPreservesCommasAndQuotes() throws {
        let sentence = "Could I have a coffee, please?"
        let pack = try PackParser.parse(sentence + "\r\n\"No, thanks!\"", title: "", format: .plain)
        #expect(pack.words.map(\.word) == [sentence, "\"No, thanks!\""])
        let table = try PackParser.parse("bank\t银行\nBANK\t河岸", title: "Bank", format: .plain)
        #expect(table.words.first?.meaning == "银行\n河岸")
        let csv = try PackParser.parse("bank,银行\nBANK,河岸\nbank,银行", title: "Bank", format: .csv)
        #expect(csv.words == table.words)
        #expect(try csv.validated() == csv)
    }

    @Test func alternateMeaningsRequireExplicitOptInAndNeverResetStudy() throws {
        let db = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = db.mainContext
        let word = VocabWord(word: "bank", gloss: "银行")
        word.repetitions = 17
        word.categoryOverrideRaw = "bank"
        let folder = WordFolder(name: "School")
        context.insert(folder)
        context.insert(word)
        folder.words = [word]
        try context.save()
        let pack = try PackParser.parse("Bank,河岸", title: "Bank", format: .csv)
        let result = try PackLibrary.importPack(pack, selection: [0], to: folder.id, container: db)
        #expect(result.newCount == 0)
        #expect(try ModelContext(db).fetch(FetchDescriptor<VocabWord>()).first?.meaning == "银行")
        for _ in 0..<2 {
            _ = try PackLibrary.importPack(pack, selection: [0], to: folder.id, appendMeanings: true, container: db)
        }
        let check = ModelContext(db)
        let merged = try #require(check.fetch(FetchDescriptor<VocabWord>()).first)
        #expect(merged.meaning == "银行\n河岸")
        #expect(merged.repetitions == 17 && merged.categoryOverrideRaw == "bank")
        #expect(merged.folders.count == 1)
        #expect(try check.fetchCount(FetchDescriptor<VocabWord>()) == 1)
        #expect(try check.fetch(FetchDescriptor<WordFolder>()).first?.words.count == 1)
    }

    @Test func previewAndImportUseTheSameNormalizedKeysAndCounts() throws {
        let db = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = db.mainContext
        let original = VocabWord(word: "receipt")
        context.insert(original)
        let settings = UserSettings.current(in: context)
        settings.newWordsPerDay = 3
        try context.save()
        let pack = try PackParser.parse("word,meaning\nreceipt!,票据\nRECEIPT,票据\nbank,银行\nBank,河岸\n" +
            (1...18).map { "item \($0),项目" }.joined(separator: "\n"), title: "School")
        #expect(pack.words.count == 20)
        let result = try PackLibrary.importPack(pack, selection: Set(pack.words.indices), sourceName: "school.csv", inputSource: "file", container: db)
        #expect(result.newCount == 19 && result.linkedCount == 20)
        let check = ModelContext(db)
        let history = try check.fetch(FetchDescriptor<LearningRecord>())
        #expect(history.count == 1 && history.first?.existingCount == 1)
        #expect(history.first?.folderID == result.folderID && history.first?.originalInput == "school.csv")
        #expect(history.first?.words.count == 20 && history.first?.inputSource == "file")
        let words = try check.fetch(FetchDescriptor<VocabWord>())
        #expect(words.first(where: { $0.normalizedForm == "bank" })?.meaning == "银行\n河岸")
        #expect(StudyStore.plan(settings: settings, words: words, logs: []).newIDs.count == 3)
    }

    @Test func onDemandAIExcludesKnownUnselectedAndDefinedWords() {
        let pack = WordPack(title: "Cafe", words: [
            PackWord(word: "cup"), PackWord(word: "bread", meaning: "面包"),
            PackWord(word: "milk"), PackWord(word: "sleeve"), PackWord(word: "tea", meaning: " ")
        ])
        #expect(pack.missingIndices(selection: [0,1,3,4], known: ["cup"]) == [3,4])
    }

    @Test func sharingCSVAndMagpieRoundTripWithoutPersonalMetadata() throws {
        let word = VocabWord(word: "one, two", gloss: "一\n二", contextSnippet: "private")
        word.exampleSentence = "Say \"one, two\"."
        word.exampleTranslation = "说一二。"
        let pack = PackLibrary.export(title: "Cafe", words: [word])
        let csv = pack.csvData()
        let text = String(decoding: csv, as: UTF8.self)
        #expect(!text.contains("private") && !text.contains("scene") && !text.contains("added"))
        #expect(try PackParser.read(csv, name: "Cafe.csv") == pack)
        #expect(try PackParser.read(pack.encoded(), name: "Cafe.pickle") == pack)
        #expect(try PackParser.read(pack.encoded(), name: "Cafe.magpie") == pack)
    }

    @Test func startersAndBookmarksSurviveRoundTripUntilExplicitWipe() throws {
        let db = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = db.mainContext
        #expect(StarterPacks.all.count == 3)
        for (pack, category) in zip(StarterPacks.all, StarterPacks.categories) {
            let saved = try SavedWordPack(pack: pack, scene: category)
            context.insert(saved)
            #expect(saved.pack == pack && saved.category == category)
        }
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<VocabWord>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<LearningRecord>()) == 0)
        try WordLibrary.wipeAll(context)
        #expect(try ModelContext(db).fetchCount(FetchDescriptor<SavedWordPack>()) == 0)
    }

    @Test func wordIsNotMistakenForAHeaderWhenItHasAMeaning() throws {
        let pack = try PackParser.parse("word,单字\nletter,字母", title: "Alphabet", format: .csv)
        #expect(pack.words.count == 2 && pack.words.first?.word == "word")
        let reordered = try PackParser.parse("释义,英文\n字母,letter", title: "Alphabet", format: .csv)
        #expect(reordered.words.first?.word == "letter")
    }

    @Test func rejectsOversizeInputAndDeletedDestinationsWithoutPartialWrites() throws {
        #expect(throws: PackError.self) { try PackParser.read(Data(repeating: 1, count: 2_000_001), name: "data.csv") }
        #expect(throws: PackError.self) { try PackParser.parse(String(repeating: "x\n", count: 1001), title: "Test") }
        let db = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let pack = WordPack(title: "Cafe", words: [PackWord(word: "latte")])
        #expect(throws: PackError.self) { try PackLibrary.add(pack, selection: [0], to: UUID(), container: db) }
        #expect(try db.mainContext.fetchCount(FetchDescriptor<VocabWord>()) == 0)
        #expect(try db.mainContext.fetchCount(FetchDescriptor<LearningRecord>()) == 0)
    }
}
