import Foundation
import SwiftData
import Testing
import UIKit
@testable import SnapLingo

@MainActor
struct SampleSceneTests {
    @Test func samplePhotosAndWordsAreAvailableOffline() throws {
        for sample in SampleScene.allCases {
            for language in NativeLanguage.allCases {
                let draft = sample.draft(language: language)
                let extraction = try #require(draft.extraction)
                #expect(!draft.fromCamera)
                #expect(draft.image.size.width > 0)
                #expect(extraction.candidates.count == 3)
                #expect(draft.ocr.tokens.map(\.key) == extraction.candidates.map(\.key))
                for candidate in extraction.candidates {
                    #expect(!candidate.gloss.isEmpty)
                    #expect(candidate.sampleExample?.localizedCaseInsensitiveContains(candidate.word) == true)
                    #expect((candidate.sampleTranslation == nil) == (language == .english))
                }
            }
        }
        let english = SampleScene.bakery.draft(language: .english)
        let chinese = SampleScene.bakery.draft(language: .simplifiedChinese)
        #expect(english.extraction?.candidates.first?.gloss == "naturally fermented bread")
        #expect(chinese.extraction?.candidates.first?.gloss == "酸种面包")
    }

    @Test func correctedSpellingPreservesPhotoLocationAndRejectsDuplicates() throws {
        let original = WordCandidate(word: "b0nd", lemma: "b0nd", partOfSpeech: "noun", cefrRaw: 4, gloss: "old")
        #expect(original.correctingSpelling(to: "  ! ", occupied: []) == nil)
        #expect(original.correctingSpelling(to: " BOND ", occupied: ["bond"]) == nil)
        let fixed = try #require(original.correctingSpelling(to: "  bond ", occupied: []))
        #expect(fixed.word == "b0nd")
        #expect(fixed.displayWord == "bond")
        #expect(fixed.gloss.isEmpty && fixed.partOfSpeech.isEmpty && fixed.cefr == nil)
        let scan = Scan()
        scan.candidates = [fixed]
        scan.tokens = [OCRToken(id: 0, text: "b0nd", rect: .zero, lineIndex: 0)]
        let matcher = TokenMatcher(tokens: scan.tokens, candidates: scan.candidates)
        #expect(matcher.tokenIDs(for: ["bond"]) == [0])
        #expect(!scan.isSamplePhoto)
    }

    @Test func onlySelectedWordsEnterFirstReview() throws {
        let db = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let reader = db.mainContext
        let writer = ModelContext(db)
        let draft = SampleScene.bakery.draft(language: .simplifiedChinese)
        let extraction = try #require(draft.extraction)
        let keys: Set<String> = ["sourdough", "almond"]
        let scan = try WordLibrary.saveNewScan(draft: draft, title: extraction.title, scene: extraction.scene,
                                               candidates: extraction.candidates, selectedKeys: keys, context: writer)
        let words = try reader.fetch(FetchDescriptor<VocabWord>())
        #expect(Set(words.map(\.normalizedForm)) == keys)
        #expect(words.allSatisfy { $0.explanationStatus == .ready && !$0.exampleTranslation.isEmpty })
        let session = StudySession.make(scope: .scan(scan.id), context: reader)
        #expect(session.newWordIDs == Set(words.map(\.id)))
        #expect(session.current != nil)

        let saved = try #require(reader.fetch(FetchDescriptor<Scan>()).first)
        #expect(saved.candidates.count == 3)
        #expect(saved.isSamplePhoto)
        #expect(!saved.isPersonalPhoto)
        #expect(WeeklyEnglish(words: words, scans: [saved], logs: []).photos == 0)
        #expect(saved.displayTitle.contains(String(localized: "示例")))
        #expect(StudySession.make(scope: .day(saved.createdAt), context: reader).isFinished)
        let personal = Scan(createdAt: saved.createdAt.addingTimeInterval(-60))
        reader.insert(personal)
        words.first?.scans.append(personal)
        #expect(words.first?.latestScan?.id == personal.id)
        words.first?.explanation = "My own explanation"
        let firstID = words.first?.id
        let added = try WordLibrary.addWords(saved.candidates, to: saved, context: reader)
        try reader.save()
        #expect(try reader.fetchCount(FetchDescriptor<VocabWord>()) == 3)
        #expect(added.first(where: { $0.id == firstID })?.explanation == "My own explanation")
        #expect(added.first(where: { $0.word == "glaze" })?.explanationStatus == .ready)
    }
}
