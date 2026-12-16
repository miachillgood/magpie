import Foundation
import SwiftData

/// A saved encounter, independent of the vocabulary's learning state. Audio is never stored.
@Model final class LearningRecord {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var kind: String = "expression"
    var inputSource: String = "text"
    var title: String = ""
    var originalInput: String = ""
    var newCount: Int = 0
    var existingCount: Int = 0
    var folderID: UUID?
    @Relationship(deleteRule: .nullify, inverse: \VocabWord.records)
    var words: [VocabWord] = []

    init(id: UUID = UUID(), kind: String, title: String, input: String = "", source: String = "text") {
        self.id = id; self.kind = kind; self.title = title
        originalInput = input; inputSource = source
    }
}

struct CaptureReceipt {
    var recordID: UUID
    var linkedIDs: Set<UUID>
    var createdIDs: Set<UUID>
}

enum RecordError: LocalizedError {
    case noNewLinks
    var errorDescription: String? { String(localized: "这些词已经收下了。") }
}

enum RecordLibrary {
    /// 调用方与单词、文件夹一起保存，一次导入只有一条记录。
    @discardableResult
    static func recordImport(title: String, source: String, words: [VocabWord],
                             createdIDs: Set<UUID>, folder: WordFolder?, inputSource: String = "file", in context: ModelContext) -> LearningRecord? {
        var seen = Set<UUID>()
        let unique = words.filter { seen.insert($0.id).inserted }
        guard !unique.isEmpty else { return nil }
        let record = LearningRecord(kind: "import", title: title, input: source, source: inputSource)
        context.insert(record)
        record.folderID = folder?.id
        record.words = unique
        record.newCount = seen.intersection(createdIDs).count
        record.existingCount = unique.count - record.newCount
        return record
    }

    static func remove(id: UUID, container: ModelContainer) throws {
        let writer = ModelContext(container)
        if let record = try writer.fetch(FetchDescriptor<LearningRecord>(predicate: #Predicate { $0.id == id })).first {
            writer.delete(record)
            try writer.save()
        }
    }

    /// All writes use an isolated transaction: failed saves cannot roll back another screen's work.
    static func collect(_ suggestions: [ExpressionSuggestion], recordID: UUID, input: String,
                        source: String, container: ModelContainer) throws -> CaptureReceipt {
        let context = ModelContext(container)
        let records = try context.fetch(FetchDescriptor<LearningRecord>(predicate: #Predicate { $0.id == recordID }))
        let record = records.first { $0.id == recordID } ?? LearningRecord(id: recordID, kind: "expression", title: String(input.prefix(80)), input: input, source: source)
        if record.modelContext == nil { context.insert(record) }
        var byKey = Dictionary(try context.fetch(FetchDescriptor<VocabWord>()).map { ($0.normalizedForm, $0) }, uniquingKeysWith: { a, _ in a })
        var receipt = CaptureReceipt(recordID: recordID, linkedIDs: [], createdIDs: [])
        for item in suggestions {
            let key = item.phrase.normalizedWordKey
            guard !key.isEmpty else { continue }
            let word: VocabWord
            if let found = byKey[key] { word = found }
            else {
                word = VocabWord(word: item.phrase, gloss: item.meaning)
                word.explanation = item.meaning
                word.exampleSentence = item.example
                word.exampleTranslation = item.translation
                word.sceneNote = item.note; word.explanationStatus = .ready
                word.automaticCategoryRaw = item.scene
                context.insert(word); byKey[key] = word
                receipt.createdIDs.insert(word.id)
            }
            if !record.words.contains(where: { $0.id == word.id }) {
                record.words.append(word); receipt.linkedIDs.insert(word.id)
            }
        }
        guard !receipt.linkedIDs.isEmpty else { throw RecordError.noNewLinks }
        record.newCount += receipt.createdIDs.count
        record.existingCount += receipt.linkedIDs.count - receipt.createdIDs.count
        try context.save()
        return receipt
    }

    static func undo(_ receipt: CaptureReceipt, container: ModelContainer) throws {
        let context = ModelContext(container)
        let id = receipt.recordID
        guard let record = try context.fetch(FetchDescriptor<LearningRecord>(predicate: #Predicate { $0.id == id })).first else { return }
        let candidates = record.words.filter { receipt.linkedIDs.contains($0.id) }
        let reviewed = Set(try context.fetch(FetchDescriptor<ReviewLog>()).map(\.wordID))
        record.words.removeAll { receipt.linkedIDs.contains($0.id) }
        record.newCount = max(0, record.newCount - receipt.createdIDs.count)
        record.existingCount = max(0, record.existingCount - (receipt.linkedIDs.count - receipt.createdIDs.count))
        for word in candidates where receipt.createdIDs.contains(word.id) {
            if word.scans.isEmpty && word.folders.isEmpty && word.records.allSatisfy({ $0.id == record.id }) &&
                !reviewed.contains(word.id) && word.lastReviewedAt == nil && word.introducedAt == nil &&
                word.categoryOverrideRaw.isEmpty && word.state == .new && !word.excludedFromReview && word.repetitions == 0 {
                context.delete(word)
            }
        }
        if record.words.isEmpty { context.delete(record) }
        try context.save()
    }
}
