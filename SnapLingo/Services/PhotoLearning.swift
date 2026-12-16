import Foundation

extension Scan {
    /// Bundled samples keep their offline examples, even if the user renames the scene.
    var isPersonalPhoto: Bool { !isVoice && !candidates.contains { $0.sampleExample != nil } }
}

struct PreviousSighting: Identifiable {
    let word: VocabWord
    let firstPhoto: Scan
    var id: UUID { word.id }

    static func ocrMatches(words: [VocabWord], tokens: [OCRToken], candidates: [WordCandidate]) -> [WordCandidate] {
        guard !tokens.isEmpty, !words.isEmpty, Set(tokens.map(\.id)).count == tokens.count else { return [] }
        var known = Set(candidates.map(\.key))
        let matcher = TokenMatcher(tokens: tokens)
        let forms = matcher.possibleStarts
        var extra: [WordCandidate] = []
        for word in words {
            let key = word.normalizedForm
            guard !known.contains(key), let first = key.split(separator: " ").first,
                  forms.contains(String(first)),
                  let hit = matcher.occurrences(of: word.word).first else { continue }
            known.insert(key)
            extra.append(WordCandidate(word: hit.map(\.text).joined(separator: " "), lemma: word.word,
                                       partOfSpeech: word.partOfSpeech, cefrRaw: word.cefrRaw, gloss: word.gloss))
        }
        return extra
    }

    static func matches(words: [VocabWord], candidates: [WordCandidate]) -> [PreviousSighting] {
        let keys = Set(candidates.map(\.key))
        return words.compactMap { word in
            guard keys.contains(word.normalizedForm),
                  let first = word.scans.filter({ $0.isPersonalPhoto }).min(by: { $0.createdAt < $1.createdAt })
            else { return nil }
            return PreviousSighting(word: word, firstPhoto: first)
        }.sorted { $0.word.normalizedForm < $1.word.normalizedForm }
    }
}

/// Local calendar days, including today. A repeat counts once per word, not once per scan.
struct WeeklyEnglish {
    let start: Date
    let end: Date
    let added: Int
    let photos: Int
    let repeats: [VocabWord]
    let remembered: Int
    let studied: Int
    let topScene: SceneType?

    init(words: [VocabWord], scans: [Scan], logs: [ReviewLog], now: Date = .now, calendar: Calendar = .current) {
        let firstDay = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
        start = firstDay
        end = now
        let range = firstDay...now
        added = Set(words.lazy.filter { range.contains($0.addedAt) }.map(\.normalizedForm)).count
        let recent = scans.filter { range.contains($0.createdAt) && $0.isPersonalPhoto }
        photos = recent.count
        let counts = Dictionary(grouping: recent, by: \.scene).mapValues(\.count)
        topScene = SceneType.allCases.filter { counts[$0] != nil }.max { counts[$0, default: 0] < counts[$1, default: 0] }

        var sightings: [String: VocabWord] = [:]
        for scan in recent {
            for word in scan.words where sightings[word.normalizedForm] == nil {
                if word.scans.contains(where: { $0.id != scan.id && $0.createdAt <= scan.createdAt && $0.isPersonalPhoto }) {
                    sightings[word.normalizedForm] = word
                }
            }
        }
        repeats = sightings.values.sorted { $0.normalizedForm < $1.normalizedForm }

        // Use each word's most recent recorded answer, including later misses.
        var latest: [UUID: ReviewLog] = [:]
        for log in logs where range.contains(log.reviewedAt) {
            if let prior = latest[log.wordID], prior.reviewedAt > log.reviewedAt { continue }
            latest[log.wordID] = log
        }
        studied = latest.count
        remembered = latest.values.filter { $0.rating.isSuccess }.count
    }
}
