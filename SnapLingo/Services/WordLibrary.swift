//
//  WordLibrary.swift
//  SnapLingo
//

import Foundation
import NaturalLanguage
import SwiftData
import UIKit

/// 单词和场景的增删改（所有写操作都走这里，保证只有一份数据）
enum WordLibrary {

    // MARK: - 保存场景

    struct ScanDraft {
        var image: UIImage
        var ocr: OCRResult
        var extraction: SceneExtraction?
        /// AI 挑词失败时的提示（仍然可以在照片上点词）
        var aiError: String? = nil
        /// 相机现拍的（相册里的照片可能是在别处拍的，不定位）
        var fromCamera = false
    }

    /// 「说一说」：AI 从原话里推荐的词，等用户挑
    struct VoiceDraft {
        var transcript: String
        var extraction: SceneExtraction
    }

    /// 记下拍照的街区（定位往往比选词慢，保存后再补上）
    static func setPlace(_ place: ScanPlace, on scan: Scan, context: ModelContext) {
        scan.neighborhood = place.neighborhood
        scan.latitude = place.latitude
        scan.longitude = place.longitude
        try? context.save()
    }

    /// 创建一个新场景并保存选中的词
    @discardableResult
    static func saveNewScan(
        draft: ScanDraft,
        title: String,
        placeName: String = "",
        scene: SceneType,
        candidates: [WordCandidate],
        selectedKeys: Set<String>,
        context: ModelContext
    ) throws -> Scan {
        let scan = Scan()
        if candidates.contains(where: { $0.sampleExample != nil }) { scan.sourceRaw = "sample" }
        scan.title = title
        // 用户改标题时把店名删了，就不再当店名用
        scan.placeName = title.localizedCaseInsensitiveContains(placeName) ? placeName : ""
        scan.scene = scene
        scan.imageData = draft.image.jpegData(compressionQuality: 0.82)
        scan.thumbnailData = ImageUtilities.jpeg(draft.image, maxDimension: 600, quality: 0.75)
        scan.imageAspectRatio = draft.image.size.height > 0 ? Double(draft.image.size.width / draft.image.size.height) : 1
        scan.ocrText = draft.ocr.fullText
        scan.tokens = draft.ocr.tokens
        scan.lines = draft.ocr.lines
        scan.candidates = candidates
        context.insert(scan)

        try addWords(candidates.filter { selectedKeys.contains($0.key) }, to: scan, context: context)
        try context.save()
        return scan
    }

    /// 「说一说」的场景：没有照片，原话存在 ocrText 里，首页显示成一张场景卡
    @discardableResult
    static func saveVoiceScene(
        title: String,
        placeName: String,
        scene: SceneType,
        transcript: String,
        candidates: [WordCandidate],
        selectedKeys: Set<String>,
        context: ModelContext
    ) throws -> Scan {
        let scan = Scan()
        scan.sourceRaw = "voice"
        scan.title = title
        scan.placeName = title.localizedCaseInsensitiveContains(placeName) ? placeName : ""
        scan.scene = scene
        scan.ocrText = transcript
        scan.candidates = candidates
        context.insert(scan)

        try addWords(candidates.filter { selectedKeys.contains($0.key) }, to: scan, context: context)
        try context.save()
        return scan
    }

    /// 把候选词加入词库并关联到场景；已存在的词只补关联
    @discardableResult
    static func addWords(_ candidates: [WordCandidate], to scan: Scan, context: ModelContext) throws -> [VocabWord] {
        let existing = try context.fetch(FetchDescriptor<VocabWord>())
        var byKey = Dictionary(existing.map { ($0.normalizedForm, $0) }, uniquingKeysWith: { first, _ in first })
        var touched: [VocabWord] = []

        for candidate in candidates {
            let key = candidate.key
            if let word = byKey[key] {
                if !word.scans.contains(where: { $0.id == scan.id }) {
                    word.scans.append(scan)
                }
                touched.append(word)
                continue
            }
            let word = VocabWord(
                word: candidate.displayWord,
                partOfSpeech: candidate.partOfSpeech,
                cefr: candidate.cefr,
                gloss: candidate.gloss,
                contextSnippet: contextLine(for: candidate, in: scan)
            )
            if let example = candidate.sampleExample {
                word.explanation = candidate.gloss
                word.exampleSentence = example
                word.exampleTranslation = candidate.sampleTranslation ?? ""
                word.explanationStatus = .ready
            }
            context.insert(word)
            word.scans.append(scan)
            byKey[key] = word
            touched.append(word)
        }
        return touched
    }

    /// 在词库里查到的词：不属于任何场景，直接加进复习。已经有了就返回原来那个
    @discardableResult
    static func addStandalone(_ candidate: WordCandidate, explanation: WordExplanation?, context: ModelContext, source: LearningRecord? = nil, save: Bool = true) -> VocabWord {
        let key = candidate.key
        let existing = (try? context.fetch(FetchDescriptor<VocabWord>(predicate: #Predicate { $0.normalizedForm == key }))) ?? []
        if let word = existing.first { return word }

        let word = VocabWord(
            word: candidate.displayWord,
            partOfSpeech: candidate.partOfSpeech,
            cefr: candidate.cefr,
            gloss: candidate.gloss
        )
        if let explanation { word.applyExplanation(explanation) }
        context.insert(word)
        if let source {
            if source.modelContext == nil { context.insert(source) }
            source.words.append(word)
            source.newCount += 1
        }
        if save { try? context.save() }
        return word
    }

    /// 「怎么说」里挑中的一句话：整句当一张卡复习，背面是母语翻译和用法提示
    @discardableResult
    static func addPhrase(_ phrasing: Phrasing, situation: String, context: ModelContext, source: LearningRecord? = nil, save: Bool = true) -> VocabWord {
        let candidate = WordCandidate(word: phrasing.text, lemma: "", partOfSpeech: "phr.", cefrRaw: 0, gloss: phrasing.translation)
        let explanation = WordExplanation(
            lemma: phrasing.text,
            partOfSpeech: "phr.",
            cefr: nil,
            gloss: phrasing.translation,
            phonetic: "",
            explanation: phrasing.note.isEmpty ? phrasing.translation : phrasing.note,
            exampleSentence: "",
            exampleTranslation: "",
            sceneNote: situation.isEmpty ? "" : String(localized: "想说「\(situation)」时用", comment: "Study card tip for a saved sentence: when you want to say <situation>")
        )
        let origin = source ?? LearningRecord(kind: "expression", title: situation.isEmpty ? phrasing.text : situation, input: situation, source: "speech")
        return addStandalone(candidate, explanation: explanation, context: context, source: origin, save: save)
    }

    /// 语境：优先找包含原文写法的那一行
    private static func contextLine(for candidate: WordCandidate, in scan: Scan) -> String {
        let surface = candidate.word.normalizedWordKey
        let lemma = candidate.key
        return scan.lines.first { $0.text.wordKeys.contains(surface) }?.text
            ?? scan.lines.first { $0.text.wordKeys.contains(lemma) }?.text
            ?? scan.lines.first { $0.text.lowercased().contains(surface) }?.text
            ?? ""
    }

    // MARK: - 删除

    /// 删除一条来源记录，保留单词、词夹和排期。
    static func delete(_ scan: Scan, context: ModelContext) throws {
        try context.save()
        let writer = ModelContext(context.container)
        let id = scan.id
        guard let target = try writer.fetch(FetchDescriptor<Scan>(predicate: #Predicate { $0.id == id })).first else { return }
        for word in target.words where word.scans.count == 1 && word.automaticCategoryRaw.isEmpty {
            word.automaticCategoryRaw = target.scene.rawValue
        }
        writer.delete(target)
        try writer.save()
        ImageCache.shared.removeAll()
    }

    static func delete(_ word: VocabWord, context: ModelContext) {
        context.delete(word)
        try? context.save()
    }

    /// 清空所有场景、单词和学习记录（设置和个人资料保留）。
    /// 逐条删除：多对多关系下批量删除会静默失败
    static func wipeAll(_ context: ModelContext) throws {
        try context.save()
        let writer = ModelContext(context.container)
        writer.autosaveEnabled = false
        func deleteAll<T: PersistentModel>(_ type: T.Type) throws {
            for item in try writer.fetch(FetchDescriptor<T>()) {
                writer.delete(item)
            }
        }
        try deleteAll(WatchSyncReceipt.self)
        let settings = try writer.fetch(FetchDescriptor<UserSettings>(sortBy: [SortDescriptor(\.createdAt)])).first ?? UserSettings()
        if settings.modelContext == nil { writer.insert(settings) }
        settings.watchResetAt = Date()
        try deleteAll(SavedWordPack.self)
        try deleteAll(LearningRecord.self)
        try deleteAll(Scan.self)
        try deleteAll(WordFolder.self)
        try deleteAll(VocabWord.self)
        try deleteAll(ReviewLog.self)
        try deleteAll(WordFamiliarity.self)
        try writer.save()
        ImageCache.shared.removeAll()
    }

    // MARK: - 文件夹

    /// 最近用过的在前
    static func folders(_ context: ModelContext) -> [WordFolder] {
        (try? context.fetch(FetchDescriptor<WordFolder>(sortBy: [SortDescriptor(\.lastUsedAt, order: .reverse)]))) ?? []
    }

    @discardableResult
    static func createFolder(name: String, iconName: String, context: ModelContext) -> WordFolder {
        let folder = WordFolder(name: name.trimmingCharacters(in: .whitespacesAndNewlines), iconName: iconName)
        context.insert(folder)
        try? context.save()
        return folder
    }

    static func update(_ folder: WordFolder, name: String, iconName: String, context: ModelContext) {
        folder.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        folder.iconName = iconName
        try? context.save()
    }

    /// 只删文件夹，里面的词还在
    static func delete(_ folder: WordFolder, context: ModelContext) {
        context.delete(folder)
        try? context.save()
    }

    /// 选词页只处理主动选择的文件夹和词，不让最近用过的文件夹或旧词跟着写入。
    static func fileSelectedWords(_ keys: Set<String>, in folderIDs: Set<UUID>, context: ModelContext) throws {
        guard !keys.isEmpty, !folderIDs.isEmpty else { return }
        let picked = try context.fetch(FetchDescriptor<VocabWord>(predicate: #Predicate { keys.contains($0.normalizedForm) }))
        guard !picked.isEmpty else { return }
        let targets = try context.fetch(FetchDescriptor<WordFolder>(predicate: #Predicate { folderIDs.contains($0.id) }))
        for folder in targets {
            add(picked, to: folder, context: context)
        }
    }

    /// 放进文件夹（已经在里面的不重复放）
    static func add(_ words: [VocabWord], to folder: WordFolder, now: Date = Date(), context: ModelContext) {
        let existing = Set(folder.words.map(\.id))
        folder.words.append(contentsOf: words.filter { !existing.contains($0.id) })
        folder.lastUsedAt = now
        try? context.save()
    }

    static func remove(_ word: VocabWord, from folder: WordFolder, context: ModelContext) {
        remove([word], from: folder, context: context)
    }

    static func remove(_ words: [VocabWord], from folder: WordFolder, context: ModelContext) {
        let ids = Set(words.map(\.id))
        folder.words.removeAll { ids.contains($0.id) }
        try? context.save()
    }

    /// 放进目标文件夹；有来源的话从来源里拿出来
    static func move(_ words: [VocabWord], from source: WordFolder?, to target: WordFolder, context: ModelContext) {
        add(words, to: target, context: context)
        if let source, source.id != target.id { remove(words, from: source, context: context) }
    }

    /// 手动改分类，以后这些词就按这个分类算
    static func setCategory(_ words: [VocabWord], to scene: SceneType, context: ModelContext) {
        words.forEach { $0.categoryOverrideRaw = scene.rawValue }
        try? context.save()
    }

    /// 批量从词库删除。逐条删：多对多关系下批量删除会静默失败
    static func delete(_ words: [VocabWord], context: ModelContext) {
        words.forEach { context.delete($0) }
        try? context.save()
    }

    // MARK: - 状态

    static func setMastered(_ word: VocabWord, _ mastered: Bool, context: ModelContext, save: Bool = true) {
        word.excludedFromReview = mastered
        if mastered {
            word.state = .mastered
            LevelService.recordFamiliarity(key: word.normalizedForm, confidence: 0.95, source: .mastery, in: context)
        } else {
            word.state = word.introducedAt == nil ? .new : (word.intervalDays >= SpacedRepetition.masteredThreshold ? .mastered : .learning)
            word.dueDate = Calendar.current.startOfDay(for: Date())
        }
        if save { try? context.save() }
    }

    // MARK: - 词形还原

    /// 用 NaturalLanguage 取原形（照片上点选的词没有经过 Claude）
    nonisolated static func lemma(of word: String) -> String {
        lemmas(of: [word]).first ?? word.normalizedWordKey
    }

    /// 批量取原形（复用同一个 tagger）
    nonisolated static func lemmas(of words: [String]) -> [String] {
        let tagger = NLTagger(tagSchemes: [.lemma])
        return words.map { word in
            guard !word.isEmpty else { return "" }
            tagger.string = word
            let (tag, _) = tagger.tag(at: word.startIndex, unit: .word, scheme: .lemma)
            let lemma = tag?.rawValue ?? ""
            return lemma.isEmpty ? word.normalizedWordKey : lemma.normalizedWordKey
        }
    }
}

// MARK: - 后台批量生成解释

/// 保存后在后台为新词生成解释，失败的下次自动重试
@Observable
final class ExplanationQueue {
    static let shared = ExplanationQueue()

    private(set) var isRunning = false
    private(set) var lastError: String?
    private let batchSize = 12
    /// 正在跑的时候又有新的请求（比如刚换了母语），跑完这一轮后再跑一轮
    private var rerunRequested = false

    func run(context: ModelContext) {
        guard !SnapLingoApp.isDemoPreview else { return }
        guard !isRunning else {
            rerunRequested = true
            return
        }
        isRunning = true
        Task {
            repeat {
                rerunRequested = false
                await process(context: context)
            } while rerunRequested
            isRunning = false
        }
    }

    /// 换了母语后，把所有词的释义重新生成一遍。
    /// 旧释义先保留着显示，新的到了再替换；简短释义清空，好让新语言的覆盖进来
    func regenerateAll(context: ModelContext) {
        for word in (try? context.fetch(FetchDescriptor<VocabWord>())) ?? [] {
            word.gloss = ""
            word.explanationStatus = .pending
        }
        try? context.save()
        run(context: context)
    }

    private func process(context: ModelContext) async {
        // 没同意用 AI 时词先留在待生成，等用户打开后再补
        guard AIConsent.isGranted else { return }

        let readyRaw = ExplanationStatus.ready.rawValue
        let descriptor = FetchDescriptor<VocabWord>(predicate: #Predicate { $0.explanationStatusRaw != readyRaw })
        let pending = (try? context.fetch(descriptor)) ?? []
        guard !pending.isEmpty else { return }
        #if DEBUG
        if DemoData.demoAI {
            pending.forEach { _ = DemoData.fillExplanation($0) }
            try? context.save()
            return
        }
        #endif

        // 按场景分组，让解释贴合场景
        let groups = Dictionary(grouping: pending) { $0.latestScan?.scene ?? .general }
        let language = UserSettings.current(in: context).nativeLanguage
        lastError = nil

        for (scene, words) in groups {
            for chunk in stride(from: 0, to: words.count, by: batchSize).map({ Array(words[$0..<min($0 + batchSize, words.count)]) }) {
                let items = chunk.map { ExplainItem(key: $0.normalizedForm, word: $0.word, context: $0.contextSnippet) }
                do {
                    let results = try await ClaudeAPIService.shared.explainWords(items, scene: scene, language: language)
                    for word in chunk {
                        guard let exp = results[word.normalizedForm] else {
                            word.explanationStatus = .failed
                            continue
                        }
                        word.applyExplanation(exp)
                        if word.gloss.isEmpty { word.gloss = exp.gloss }
                        if word.cefrRaw == 0, let level = exp.cefr { word.cefrRaw = level.rawValue }
                        if word.partOfSpeech.isEmpty { word.partOfSpeech = exp.partOfSpeech }
                    }
                } catch {
                    #if DEBUG
                    print("ExplanationQueue failed for \(scene.rawValue) (\(chunk.count) words):", error)
                    #endif
                    chunk.forEach { $0.explanationStatus = .failed }
                    lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
                try? context.save()
            }
        }
    }
}
