import Foundation
import SwiftData
import Testing
import UIKit
@testable import SnapLingo

@MainActor
struct PhotoLearningTests {
    private func tokens(_ text: [String]) -> [OCRToken] {
        text.enumerated().map { index, token in
            OCRToken(id: index, text: token,
                     rect: CGRect(x: Double(index) * 0.12, y: 0.1, width: 0.1, height: 0.05),
                     lineIndex: index / 2)
        }
    }

    @Test func masksCoverAllOccurrencesAndRejectBadGeometry() {
        var source = tokens(["Bus", "Stop", "BUS", "stops", "here"])
        let boxes = PhotoRecall.boxes(tokens: source, word: "bus stop", surface: nil)
        #expect(boxes == source.prefix(4).map(\.rect))
        #expect(PhotoRecall.boxes(tokens: source, word: "school", surface: nil).isEmpty)
        #expect(PhotoRecall.boxes(tokens: source, word: "go", surface: "here") == [source[4].rect])
        source[0].rect = .zero
        #expect(PhotoRecall.boxes(tokens: source, word: "bus stop", surface: nil).isEmpty)
        source[0].id = 1
        #expect(PhotoRecall.boxes(tokens: source, word: "stop", surface: nil).isEmpty)
    }

    @Test func ocrAddsOnlyMissingCandidatesAndFirstEncounterIsPersonal() throws {
        let db = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = db.mainContext
        let word = VocabWord(word: "bus stop", gloss: "公交站")
        context.insert(word)
        let source = tokens(["BUS", "Stops", "Bus", "stop"])
        let extra = PreviousSighting.ocrMatches(words: [word], tokens: source, candidates: [])
        #expect(extra.map(\.key) == ["bus stop"])
        #expect(PreviousSighting.ocrMatches(words: [word], tokens: source, candidates: extra).isEmpty)
        #expect(PreviousSighting.matches(words: [word], candidates: extra).isEmpty)
        let demo = Scan(createdAt: Date(timeIntervalSince1970: 0))
        demo.candidates = [WordCandidate(word: "bus stop", lemma: "", partOfSpeech: "", cefrRaw: 1,
                                         gloss: "公交站", sampleExample: "A bus stop")]
        context.insert(demo)
        word.scans.append(demo)
        let voice = Scan(createdAt: demo.createdAt)
        voice.sourceRaw = "voice"
        context.insert(voice)
        word.scans.append(voice)
        let summary = WeeklyEnglish(words: [word], scans: [demo, voice], logs: [], now: demo.createdAt)
        #expect(summary.photos == 0)
        #expect(summary.repeats.isEmpty)
        #expect(PreviousSighting.matches(words: [word], candidates: extra).isEmpty)
        let older = Scan(createdAt: .now.addingTimeInterval(-100))
        let newer = Scan()
        context.insert(newer)
        context.insert(older)
        try WordLibrary.addWords(extra, to: newer, context: context)
        try WordLibrary.addWords(extra, to: older, context: context)
        try context.save()
        let hits = PreviousSighting.matches(words: [word], candidates: extra)
        #expect(hits.map(\.firstPhoto.id) == [older.id])
        #expect(try context.fetchCount(FetchDescriptor<VocabWord>()) == 1)
        older.tokens = source
        #expect(PhotoRecall(word: word) == nil)
        older.imageData = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 80))
            .jpegData(withCompressionQuality: 0.8) { _ in }
        #expect(PhotoRecall(word: word)?.masks.count == 4)
        word.gloss = "The bus stop on Queen St"
        #expect(PhotoRecall(word: word) == nil)
    }

    @Test func weekUsesCalendarBoundariesDistinctRepeatsAndLatestRating() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Pacific/Auckland"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 9, day: 30, hour: 14)))
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 9, day: 24)))
        let db = try ModelContainer(for: SnapLingoApp.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = db.mainContext
        let old = VocabWord(word: "tea", addedAt: start.addingTimeInterval(-1))
        let new = VocabWord(word: "soup", addedAt: start)
        context.insert(old)
        context.insert(new)
        let scans = [old.addedAt, start, now, now, now.addingTimeInterval(1)].map { Scan(createdAt: $0) }
        for scan in scans {
            scan.scene = .restaurant
            context.insert(scan)
            scan.words.append(old)
        }
        scans[3].candidates = [WordCandidate(word: "tea", lemma: "", partOfSpeech: "", cefrRaw: 1,
                                              gloss: "茶", sampleExample: "Have tea")]
        scans[3].words.append(new)
        scans[2].words.append(new)
        try context.save()
        func log(_ word: VocabWord, _ rating: ReviewRating, _ date: Date) -> ReviewLog {
            ReviewLog(wordID: word.id, word: word.word, rating: rating, wasNew: false, intervalAfter: 1, reviewedAt: date)
        }
        let logs = [log(old, .again, now), log(old, .good, start), log(new, .easy, start),
                    log(new, .again, now.addingTimeInterval(1))]
        let summary = WeeklyEnglish(words: [old, new], scans: scans, logs: logs, now: now, calendar: calendar)
        #expect(summary.start == start)
        #expect(summary.photos == 2)
        #expect(summary.added == 1)
        #expect(summary.repeats.map(\.word) == ["tea"])
        #expect(summary.topScene == .restaurant)
        #expect(summary.studied == 2)
        #expect(summary.remembered == 1)
        let firstDay = WeeklyEnglish(words: [], scans: [scans[1]], logs: [], now: start, calendar: calendar)
        #expect(firstDay.repeats.map(\.word) == ["tea"])
    }
}
