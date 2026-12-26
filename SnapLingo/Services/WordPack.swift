import Foundation
import SwiftData
import CoreTransferable
import UniformTypeIdentifiers

nonisolated struct PackWord: Codable, Hashable, Sendable {
    var word: String
    var meaning: String = ""
    var partOfSpeech: String = ""
    var example: String = ""
    var translation: String = ""

    static func join(_ original: String, _ other: String) -> String {
        guard !original.isEmpty else { return other }
        var lines = Set(original.components(separatedBy: "\n").map { $0.lowercased() })
        let additions = other.components(separatedBy: "\n").filter { !$0.isEmpty && lines.insert($0.lowercased()).inserted }
        return ([original] + additions).joined(separator: "\n")
    }
}

nonisolated struct WordPack: Codable, Hashable, Sendable {
    var version = 1
    var title: String
    var summary: String = ""
    var author: String = ""
    var words: [PackWord]

    func missingIndices(selection: Set<Int>, known: Set<String>) -> [Int] {
        words.indices.filter {
            selection.contains($0) && words[$0].meaning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                !known.contains(words[$0].word.normalizedWordKey)
        }
    }

    func validated() throws -> WordPack {
        guard version == 1 else { throw PackError.invalid(String(localized: "这个词集版本暂不支持，请更新 Pickle。")) }
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              title.count <= 100, summary.count <= 1000, author.count <= 100,
              !words.isEmpty, words.count <= 1000 else {
            throw PackError.invalid(String(localized: "词集需要标题和 1–1000 个词。"))
        }
        var clean = self
        clean.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        clean.words = []
        var positions: [String: Int] = [:]
        for var row in words {
            row.word = row.word.trimmingCharacters(in: .whitespacesAndNewlines)
            row.meaning = row.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = row.word.normalizedWordKey
            guard !key.isEmpty, row.word.count <= 200 else {
                throw PackError.invalid(String(localized: "有空单词或过长内容，请检查后重试。"))
            }
            // 一个拼写共用一张复习卡。不同释义和例句在预览前合并，不能直接丢弃后续行。
            if let i = positions[key] {
                let previous = clean.words[i]
                row.word = previous.word
                row.meaning = PackWord.join(previous.meaning, row.meaning)
                row.partOfSpeech = PackWord.join(previous.partOfSpeech, row.partOfSpeech)
                row.example = PackWord.join(previous.example, row.example)
                row.translation = PackWord.join(previous.translation, row.translation)
                clean.words[i] = row
            } else {
                positions[key] = clean.words.count
                clean.words.append(row)
            }
            guard [row.meaning, row.partOfSpeech, row.example, row.translation].allSatisfy({ $0.count <= 2000 }) else {
                throw PackError.invalid(String(localized: "有空单词或过长内容，请检查后重试。"))
            }
        }
        return clean
    }
}

nonisolated enum PackError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let text) = self { return text }; return nil }
}

nonisolated enum PackParser {
    enum Format { case plain, csv, tsv }

    static func readFile(_ url: URL) throws -> WordPack {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let bytes = try file.read(upToCount: 2_000_001) ?? Data()
        return try read(bytes, name: url.lastPathComponent)
    }

    static func read(_ data: Data, name: String) throws -> WordPack {
        guard data.count <= 2_000_000 else { throw PackError.invalid(String(localized: "文件超过 2 MB，请拆分后导入。")) }
        // .magpie 是改名以前发出去的文件
        let file = name.lowercased()
        if file.hasSuffix(".pickle") || file.hasSuffix(".magpie") || file.hasSuffix(".json") {
            return try JSONDecoder().decode(WordPack.self, from: data).validated()
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw PackError.invalid(String(localized: "请将表格存成 UTF-8 CSV 后重试。"))
        }
        let url = URL(fileURLWithPath: name)
        let format: Format = switch url.pathExtension.lowercased() {
        case "csv": .csv
        case "tsv", "tab": .tsv
        default: .plain
        }
        return try parse(text, title: url.deletingPathExtension().lastPathComponent, format: format)
    }

    static func parse(_ input: String, title: String, format: Format? = nil) throws -> WordPack {
        guard input.utf8.count <= 2_000_000 else { throw PackError.invalid(String(localized: "内容太多，请分批导入。")) }
        let text = input.replacingOccurrences(of: "\u{FEFF}", with: "")
        let delimiter: Character = format == .tsv || (format != .csv && text.contains("\t")) ? "\t" : ","
        let rows: [[String]]
        if format == .plain && delimiter != "\t" {
            // 一行就是一个表达，包括逗号、引号等标点。
            var lines: [[String]] = []
            text.enumerateLines { line, stop in
                guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                lines.append([line])
                stop = lines.count > 1000
            }
            rows = lines
        } else {
            rows = try table(text, delimiter: delimiter).filter { !$0.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
        }
        guard let first = rows.first else { throw PackError.invalid(String(localized: "请先粘贴单词或选择文件。")) }
        let names = first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let wordHeaders = ["word", "单词", "英文"]
        let otherHeaders = ["meaning", "gloss", "释义", "中文", "part_of_speech", "词性", "example", "例句", "example_translation", "翻译"]
        let hasHeader = (format != .plain || delimiter == "\t") && names.contains(where: wordHeaders.contains)
            && ((names.count == 1 && rows.count > 1) || names.contains(where: otherHeaders.contains))
        func index(_ aliases: [String], fallback: Int) -> Int? {
            hasHeader ? names.firstIndex(where: { aliases.contains($0) }) : fallback
        }
        let wi = index(wordHeaders, fallback: 0)
        let mi = index(["meaning", "gloss", "释义", "中文"], fallback: 1)
        let pi = index(["part_of_speech", "词性"], fallback: 2)
        let ei = index(["example", "例句"], fallback: 3)
        let ti = index(["example_translation", "翻译"], fallback: 4)
        let entries = (hasHeader ? Array(rows.dropFirst()) : rows).map { row in
            func value(_ i: Int?) -> String { guard let i, row.indices.contains(i) else { return "" }; return row[i] }
            return PackWord(word: value(wi), meaning: value(mi), partOfSpeech: value(pi), example: value(ei), translation: value(ti))
        }
        return try WordPack(title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? String(localized: "导入的单词") : title, words: entries).validated()
    }

    // RFC 4180: quoted commas, escaped quotes and multiline fields.
    static func table(_ text: String, delimiter: Character) throws -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = ""
        let chars = Array(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
        var quoted = false, closed = false, i = 0
        while i < chars.count {
            guard row.count <= 128, rows.count <= 2000 else { throw PackError.invalid(String(localized: "内容太多，请分批导入。")) }
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 }
                    else { quoted = false; closed = true }
                } else { field.append(c) }
            } else if c == delimiter {
                row.append(field); field = ""; closed = false
            } else if c == "\n" {
                row.append(field); rows.append(row); row = []; field = ""; closed = false
            } else if c == "\"", field.isEmpty, !closed { quoted = true }
            else {
                guard !closed else { throw PackError.invalid(String(localized: "CSV 引号后的格式不正确。")) }
                field.append(c)
            }
            i += 1
        }
        guard !quoted else { throw PackError.invalid(String(localized: "CSV 有未闭合的引号。")) }
        if !field.isEmpty || !row.isEmpty || closed { row.append(field); rows.append(row) }
        return rows
    }
}

extension UTType {
    static let picklePack = UTType(exportedAs: "name.Mia.SnapLingo.wordpack", conformingTo: .json)
}

nonisolated extension WordPack {
    /// 分享只导出学习内容，不读场景原文、照片、日期、位置或排期。
    func csvData() -> Data {
        var csv = "word,part_of_speech,meaning,example,example_translation\r\n"
        for entry in words {
            csv += [entry.word, entry.partOfSpeech, entry.meaning, entry.example, entry.translation]
                .map(WordExport.escape).joined(separator: ",") + "\r\n"
        }
        return Data([0xEF, 0xBB, 0xBF]) + Data(csv.utf8)
    }

    func encoded() throws -> Data {
        let bytes = try JSONEncoder().encode(validated())
        guard bytes.count <= 2_000_000 else { throw PackError.invalid(String(localized: "文件超过 2 MB，请拆分后导入。")) }
        return bytes
    }

    func file(_ ext: String, data: Data) throws -> SentTransferredFile {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
        let url = directory.appending(path: String(name.prefix(48)) + "." + ext)
        try data.write(to: url, options: .atomic)
        return SentTransferredFile(url)
    }
}

struct PackFile: Transferable {
    let pack: WordPack
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .picklePack) { item in
            try item.pack.file("pickle", data: item.pack.encoded())
        }
    }
}

struct PackCSV: Transferable {
    let pack: WordPack
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { item in
            try item.pack.file("csv", data: item.pack.csvData())
        }
    }
}

@Model final class SavedWordPack {
    var id: UUID = UUID()
    var savedAt: Date = Date()
    var payload: Data = Data()
    var categoryRaw: String = ""
    var category: SceneType? { SceneType(rawValue: categoryRaw) }

    init(pack: WordPack, scene: SceneType? = nil) throws {
        payload = try pack.encoded()
        categoryRaw = scene?.rawValue ?? ""
    }
    var pack: WordPack? { try? JSONDecoder().decode(WordPack.self, from: payload) }
}

enum PackLibrary {
    static func export(title: String, words: [VocabWord]) -> WordPack {
        WordPack(title: title, words: words.map {
            PackWord(word: $0.word, meaning: $0.meaning, partOfSpeech: $0.partOfSpeech,
                     example: $0.exampleSentence, translation: $0.exampleTranslation)
        })
    }

    struct ImportResult { let linkedCount: Int; let newCount: Int; let folderID: UUID }

    /// A separate context gives the import one transaction without rolling back unrelated UI edits.
    @discardableResult
    static func add(_ pack: WordPack, selection: Set<Int>, to folderID: UUID? = nil, container: ModelContainer) throws -> Int {
        try importPack(pack, selection: selection, to: folderID, container: container).linkedCount
    }

    static func importPack(_ pack: WordPack, selection: Set<Int>, to folderID: UUID? = nil, sourceName: String = "", inputSource: String = "paste", appendMeanings: Bool = false, scene: SceneType? = nil, container: ModelContainer) throws -> ImportResult {
        let selected = pack.words.enumerated().compactMap { selection.contains($0.offset) ? $0.element : nil }
        guard !selected.isEmpty else { throw PackError.invalid(String(localized: "请先选择要导入的词。")) }
        var subset = pack
        subset.words = selected
        let pack = try subset.validated()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let all = try context.fetch(FetchDescriptor<VocabWord>())
        let byKey = Dictionary(all.map { ($0.normalizedForm, $0) }, uniquingKeysWith: { first, _ in first })
        let folder: WordFolder
        if let folderID {
            let folders = try context.fetch(FetchDescriptor<WordFolder>())
            guard let found = folders.first(where: { $0.id == folderID }) else { throw PackError.invalid(String(localized: "词夹已被删除，请重新选择。")) }
            folder = found
        } else {
            folder = WordFolder(name: pack.title); context.insert(folder)
        }
        var linked: [VocabWord] = []
        var created = Set<UUID>()
        var folderWords = Set(folder.words.map(\.id))
        var additions: [VocabWord] = []
        for entry in pack.words {
            let key = entry.word.normalizedWordKey
            let word: VocabWord
            if let existing = byKey[key] {
                word = existing
                if appendMeanings && !entry.meaning.isEmpty {
                    let combined = PackWord.join(existing.meaning, entry.meaning)
                    if combined != existing.meaning {
                        existing.explanation = combined
                        existing.explanationStatus = .ready
                    }
                }
            } else {
                word = VocabWord(word: entry.word, partOfSpeech: entry.partOfSpeech, gloss: entry.meaning)
                word.explanation = entry.meaning
                word.exampleSentence = entry.example
                word.exampleTranslation = entry.translation
                word.automaticCategoryRaw = scene?.rawValue ?? ""
                // 未明确请求 AI 时，不让后台补释义队列上传导入内容。
                word.explanationStatus = .ready
                context.insert(word)
                created.insert(word.id)
            }
            linked.append(word)
            if folderWords.insert(word.id).inserted { additions.append(word) }
        }
        folder.words.append(contentsOf: additions)
        RecordLibrary.recordImport(title: pack.title, source: sourceName.isEmpty ? pack.title : sourceName,
                                   words: linked, createdIDs: created, folder: folder, inputSource: inputSource, in: context)
        folder.lastUsedAt = Date()
        try context.save()
        return ImportResult(linkedCount: linked.count, newCount: created.count, folderID: folder.id)
    }
}
