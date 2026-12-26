import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct LearningToolsView: View {
    @Query(sort: \SavedWordPack.savedAt, order: .reverse) private var saved: [SavedWordPack]
    @Environment(\.modelContext) private var context
    @State private var error: String?

    var body: some View {
        List {
            Section {
                ForEach(Array(StarterPacks.all.enumerated()), id: \.offset) { index, pack in
                    NavigationLink {
                        PackPreviewView(initial: pack, inputSource: "starter", scene: StarterPacks.categories[index])
                    } label: {
                        HStack(spacing: 14) {
                            IconImage(name: StarterPacks.categories[index].iconName, size: 32)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(pack.title).font(.headline)
                                Text(pack.summary).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 6)
                    }
                }
            } header: {
                Text("Pickle 入门精选")
            } footer: {
                Text("收藏不会增加复习任务。打开词集后，可以只选想学的词。")
            }

            Section("收藏的词集") {
                if saved.isEmpty {
                    Text("还没有收藏词集").foregroundStyle(.secondary)
                }
                ForEach(saved) { bookmark in
                    if let pack = bookmark.pack {
                        NavigationLink {
                            PackPreviewView(initial: pack, inputSource: "bookmark", scene: bookmark.category)
                        } label: {
                            VStack(alignment: .leading) {
                                Text(pack.title)
                                Text("\(pack.words.count) 个词").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    do {
                        let ids = Set(offsets.map { saved[$0].id })
                        let writer = ModelContext(context.container)
                        for item in try writer.fetch(FetchDescriptor<SavedWordPack>()) where ids.contains(item.id) {
                            writer.delete(item)
                        }
                        try writer.save()
                    } catch { self.error = error.localizedDescription }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            if PackCloud.isOffered {
                Section {
                    if PackCloud.shared.origin != nil {
                        NavigationLink("公开词集") { PublicPacksView() }
                    }
                    NavigationLink {
                        SharingSettingsView()
                    } label: {
                        Label("在线分享", systemImage: "link")
                    }
                }
            }
        }
        .navigationTitle("场景词集")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { PackImportView() } label: { Label("导入", systemImage: "square.and.arrow.down") }
            }
        }
    }
}

struct PackImportView: View {
    var destinationFolderID: UUID? = nil
    @State private var text = ""
    @State private var title = ""
    @State private var csv = false
    @State private var filePicker = false
    @State private var sourceName = ""
    @State private var pack: WordPack?
    @State private var error: String?
    var body: some View {
        Form {
            Section("粘贴单词") {
                TextField("词集名称", text: $title)
                Picker("粘贴格式", selection: $csv) {
                    Text("纯文本").tag(false)
                    Text(verbatim: "CSV").tag(true)
                }.pickerStyle(.segmented)
                TextEditor(text: $text).autocorrectionDisabled().textInputAutocapitalization(.never).frame(minHeight: 180)
                    .accessibilityLabel("粘贴单词")
                Text(csv ? "每行一个词和释义，用逗号分隔。含逗号的句子请用双引号括起来。" : "每行一个词或句子，保留逗号。也可直接粘贴表格中的英文和释义两列。")
                    .font(.caption).foregroundStyle(.secondary)
                Button("预览导入") {
                    do { pack = try PackParser.parse(text, title: title, format: csv ? .csv : .plain); sourceName = ""; error = nil }
                    catch { self.error = error.localizedDescription }
                }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Section {
                Button("选择 CSV 或 Pickle 词集文件", systemImage: "doc") { filePicker = true }
                Text("最多 1000 个词、2 MB。先预览，再保存；已有词的释义和复习进度保持不变。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error { Section { Text(error).foregroundStyle(.red) } }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("批量导入")
        .fileImporter(isPresented: $filePicker, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, .json, .picklePack]) { result in
            do {
                let url = try result.get()
                pack = try PackParser.readFile(url)
                sourceName = url.lastPathComponent
                error = nil
            } catch { self.error = error.localizedDescription }
        }
        .navigationDestination(isPresented: Binding(get: { pack != nil }, set: { if !$0 { pack = nil } })) {
            if let pack { PackPreviewView(initial: pack, destinationFolderID: destinationFolderID, sourceName: sourceName, inputSource: sourceName.isEmpty ? "paste" : "file") }
        }
    }
}

struct PackPreviewView: View {
    let initial: WordPack
    let sourceName: String
    let inputSource: String
    let scene: SceneType?
    @State private var appendMeanings = false
    @Environment(\.modelContext) private var context
    @Query private var words: [VocabWord]
    @Query(sort: \WordFolder.lastUsedAt, order: .reverse) private var folders: [WordFolder]
    @Query private var bookmarks: [SavedWordPack]
    @State private var pack: WordPack
    @State private var selection: Set<Int>
    @State private var folderID: UUID?
    @State private var message: String?
    @State private var added = false
    @State private var savedNewCount: Int?
    @State private var filling = false
    @State private var consent = false
    @State private var task: Task<Void, Never>?
    init(initial: WordPack, destinationFolderID: UUID? = nil, sourceName: String = "", inputSource: String = "paste", scene: SceneType? = nil) {
        self.inputSource = inputSource
        self.scene = scene
        self.sourceName = sourceName
        _folderID = State(initialValue: destinationFolderID)
        self.initial = initial
        _pack = State(initialValue: initial)
        _selection = State(initialValue: Set(initial.words.indices))
    }
    var body: some View {
        let known = Dictionary(words.map { ($0.normalizedForm, $0.meaning) }, uniquingKeysWith: { first, _ in first })
        let newCount = savedNewCount ?? selection.filter { known[pack.words[$0].word.normalizedWordKey] == nil }.count
        let alreadySaved = bookmarks.contains { $0.pack == pack }
        let missing = pack.missingIndices(selection: selection, known: Set(known.keys))
        let hasAlternatives = selection.contains { index in
            let entry = pack.words[index]
            guard let current = known[entry.word.normalizedWordKey] else { return false }
            return PackWord.join(current, entry.meaning) != current
        }
        List {
            Section {
                TextField("词集名称", text: $pack.title).font(.title2.bold()).disabled(added || filling)
                if !pack.summary.isEmpty { Text(pack.summary) }
                if !pack.author.isEmpty { Text(pack.author).font(.caption).foregroundStyle(.secondary) }
                if !sourceName.isEmpty { Text(sourceName).font(.caption).foregroundStyle(.secondary) }
                Text("新增 \(newCount) 个 · 已有 \(selection.count - newCount) 个")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("保存到", selection: $folderID) {
                    Text("新建同名词夹").tag(nil as UUID?)
                    ForEach(folders) { Text($0.name).tag(Optional($0.id)) }
                }.disabled(added || filling)
                if hasAlternatives && !added {
                    Toggle("为已有词追加不同释义", isOn: $appendMeanings)
                }
                Button(added ? "已加入词夹" : "加入词夹与复习") { save() }
                    .disabled(selection.isEmpty || filling || added)
                if added, let folder = folders.first(where: { $0.id == folderID }) {
                    NavigationLink("查看词夹") { CollectionWordsView(source: .folder(folder)) }
                }
                Button(alreadySaved ? "已收藏" : "先收藏，稍后学习", systemImage: "bookmark") {
                    do {
                        let saved = try SavedWordPack(pack: pack, scene: scene)
                        context.insert(saved)
                        do { try context.save(); message = String(localized: "已收藏词集") }
                        catch { context.delete(saved); throw error }
                    } catch { message = error.localizedDescription }
                }.disabled(alreadySaved || filling)
                Button(filling ? "正在补充…" : "AI 补充所选词的空白释义", systemImage: "sparkles") {
                    if AIConsent.isGranted { fill(missing) } else { consent = true }
                }.disabled(filling || added || missing.isEmpty)
                Text("已有词保留原释义和进度。点 AI 补充时，只发送选中且缺少释义的新词和语言设置给 Anthropic Claude。")
                    .font(.caption).foregroundStyle(.secondary)
                if let message { Text(message).font(.callout).accessibilityAddTraits(.updatesFrequently) }
            }
            Section {
                Button(selection.count == pack.words.count ? "取消全选" : "全选") {
                    selection = selection.count == pack.words.count ? [] : Set(pack.words.indices)
                }.disabled(added || filling)
                ForEach(Array(pack.words.enumerated()), id: \.offset) { i, row in
                    Button {
                        if selection.contains(i) { selection.remove(i) } else { selection.insert(i) }
                    } label: {
                        HStack(alignment: .top) {
                            Image(systemName: selection.contains(i) ? "checkmark.circle.fill" : "circle")
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.word).font(.headline)
                                Text(row.meaning.isEmpty ? String(localized: "暂无释义") : row.meaning).foregroundStyle(.secondary)
                                if !row.example.isEmpty { Text(row.example).font(.caption) }
                                if !row.translation.isEmpty { Text(row.translation).font(.caption).foregroundStyle(.secondary) }
                                if let previous = known[row.word.normalizedWordKey], !added {
                                    Text("已有 · 保留复习进度").font(.caption).foregroundStyle(.secondary)
                                    if !previous.isEmpty && previous != row.meaning {
                                        Text("原释义 · \(previous)").font(.caption)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(added || filling)
                        .accessibilityAddTraits(selection.contains(i) ? .isSelected : [])
                }
            }
        }
        .navigationTitle("词集预览").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $consent) {
            ScrollView {
                AIConsentView(onAgree: {
                    AIConsent.grant(context: context, fillPending: false)
                    consent = false
                    fill(missing)
                }, onDecline: { consent = false }, forImport: true)
            }
        }
        .onDisappear { task?.cancel() }
    }
    private func save() {
        do {
            let result = try PackLibrary.importPack(pack, selection: selection, to: folderID, sourceName: sourceName,
                                                    inputSource: inputSource, appendMeanings: appendMeanings,
                                                    scene: scene, container: context.container)
            savedNewCount = result.newCount
            StudyReminder.refresh(context: context)
            folderID = result.folderID
            added = true
            message = String(localized: "已加入 \(result.linkedCount) 个词。每日学习量仍按你的计划安排。")
        } catch { message = error.localizedDescription }
    }
    private func fill(_ indices: [Int]) {
        filling = true; message = nil
        let language = UserSettings.current(in: context).nativeLanguage
        task = Task { @MainActor in
            defer { filling = false }
            do {
                for start in stride(from: 0, to: indices.count, by: 10) {
                    try Task.checkCancellation()
                    let chunk = Array(indices[start..<min(start + 10, indices.count)])
                    let items = chunk.map { ExplainItem(key: String($0), word: pack.words[$0].word, context: "") }
                    let results = try await ClaudeAPIService.shared.explainWords(items, scene: .general, language: language)
                    try Task.checkCancellation()
                    for i in chunk {
                        if let value = results[String(i)] {
                            pack.words[i].meaning = value.gloss.isEmpty ? value.explanation : value.gloss
                            if pack.words[i].example.isEmpty && pack.words[i].translation.isEmpty {
                                pack.words[i].example = value.exampleSentence
                                pack.words[i].translation = value.exampleTranslation
                            }
                        }
                    }
                }
                message = indices.contains { pack.words[$0].meaning.isEmpty }
                    ? String(localized: "部分词仍缺少释义，可以重试。")
                    : String(localized: "补充完成，请检查后保存。")
            } catch is CancellationError {} catch { message = error.localizedDescription }
        }
    }
}

struct PackShareView: View {
    let pack: WordPack
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(pack.title).font(.title2.bold())
                    Text("\(pack.words.count) 个词 · 分享释义与例句，不包含照片、地点或复习进度。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Section("发送文件") {
                    if (try? pack.encoded()) != nil {
                        ShareLink(item: PackFile(pack: pack), preview: SharePreview(pack.title)) {
                            Label("分享 Pickle 词集", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Text("词集过大或内容过长，请分批分享。").foregroundStyle(.secondary)
                    }
                    ShareLink(item: PackCSV(pack: pack), preview: SharePreview("Pickle CSV")) {
                        Label("导出 CSV 表格", systemImage: "tablecells")
                    }
                }
                if PackCloud.isOffered, PackCloud.shared.origin != nil {
                    Section {
                        NavigationLink {
                            PublishPackView(pack: pack)
                        } label: {
                            Label("创建分享链接", systemImage: "link")
                        }
                    }
                }
            }
            .navigationTitle("分享词集").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
