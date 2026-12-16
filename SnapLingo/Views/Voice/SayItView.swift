import SwiftUI
import SwiftData

struct SayItView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WordFolder.lastUsedAt, order: .reverse) private var folders: [WordFolder]
    @State private var recorder = VoiceRecorder()
    @State private var inputText = ""
    @State private var recordingError: String?
    @State private var recording = false
    @State private var resultTone = "日常自然"
    @State private var locale = "zh-CN"
    @State private var didSetLanguage = false
    @FocusState private var editing: Bool
    @State private var tone = "日常自然"
    @State private var result: ExpressionSuggestions?
    @State private var resultInput = ""
    @State private var recordID = UUID()
    @State private var source = "text"
    @State private var resultSource = "text"
    @State private var saved: Set<Int> = []
    @State private var selected: Set<Int> = []
    @State private var receipt: CaptureReceipt?
    @State private var lastIndices: Set<Int> = []
    @State private var busy = false
    @State private var preparing = false
    @State private var consent = false
    @State private var creatingFolder = false
    @State private var message: String?
    @State private var task: Task<Void, Never>?
    @State private var recordingTask: Task<Void, Never>?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("你想说什么？").font(.title2.bold())
                TextEditor(text: $inputText).scrollContentBackground(.hidden).frame(minHeight: 110)
                    .padding(8).background(Theme.card, in: .rect(cornerRadius: 14))
                    .accessibilityLabel("描述或输入你想表达的意思")
                    .focused($editing)
                    .disabled(busy || preparing || recording)
                Text("例如：杯子下面的垫子，还有套在杯子外面的纸圈。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(recording ? "停止录音" : "说一说", systemImage: recording ? "stop.circle.fill" : "mic.fill") {
                        editing = false
                        if recording { stopRecording() } else { startRecording() }
                    }.disabled(preparing || busy)
                    Spacer()
                    Picker("说话语言", selection: $locale) {
                        Text("普通话").tag("zh-CN")
                        Text("粤语").tag("zh-HK")
                        Text(verbatim: "English").tag("en-NZ")
                        ForEach([NativeLanguage.traditionalChinese, .japanese, .korean, .spanish, .portuguese]) { language in
                            if let code = VoiceRecorder.speechLocale(for: language)?.identifier {
                                Text(verbatim: language.endonym).tag(code)
                            }
                        }
                    }.disabled(recording || preparing)
                }
                if recording { Text(recorder.english).foregroundStyle(.secondary) }
                if preparing { ProgressView() }
                DisclosureGroup("表达偏好") {
                    Picker("语气", selection: $tone) {
                        Text("日常自然").tag("日常自然"); Text("更礼貌").tag("更礼貌"); Text("更随意").tag("更随意")
                    }
                    Text("每次最多录音 50 秒，不保存音频。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .disabled(busy)
                Text("生成时会将输入或修订后的文字发送给 Anthropic Claude。").font(.caption).foregroundStyle(.secondary)
                if let error = recordingError { Text(error).foregroundStyle(.red) }
                Button(busy ? "正在找合适的说法…" : "找个说法", systemImage: "sparkles") {
                    editing = false
                    if AIConsent.isGranted { generate() } else { consent = true }
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || preparing || recording || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || inputText.count > 2000)
                if inputText.count > 2000 { Text("请分次描述，每次最多 2000 字。").foregroundStyle(.red) }
                if let result {
                    Text("点卡片收下，沿左侧加号滑动可多选").font(.headline)
                    if !result.notice.isEmpty { Text(result.notice).font(.callout) }
                    ExpressionCards(items: result.items, saved: saved, selected: $selected,
                                    enabled: canCollect, onCollect: collect)
                    if inputText != resultInput || tone != resultTone { Text("内容或语气有变，请重新生成。").font(.caption) }
                    if !saved.isEmpty {
                        Menu("放入词夹", systemImage: "folder") {
                            ForEach(folders) { folder in Button(folder.name) { addToFolder(folder) } }
                            Button("新建词夹", systemImage: "plus") { creatingFolder = true }
                        }
                    }
                }
            }.padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.mist)
        .safeAreaInset(edge: .bottom) {
            if let message {
                HStack {
                    Text(message).font(.callout).accessibilityAddTraits(.updatesFrequently)
                    Spacer(minLength: 8)
                    if !selected.isEmpty {
                        Button("重试保存") { collect(selected) }.disabled(!canCollect)
                    } else if receipt != nil { Button("撤销", action: undo) }
                }.padding(16).background(.regularMaterial)
            }
        }
        .navigationTitle("这个怎么说").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $consent) {
            ScrollView {
                AIConsentView(onAgree: { AIConsent.grant(context: context); consent = false; generate() },
                              onDecline: { consent = false }, forExpressions: true)
            }
        }
        .sheet(isPresented: $creatingFolder) { FolderEditorView { addToFolder($0) } }
        .onAppear {
            guard !didSetLanguage else { return }
            let language = UserSettings.current(in: context).nativeLanguage
            locale = VoiceRecorder.speechLocale(for: language)?.identifier ?? "en-NZ"
            didSetLanguage = true
        }
        .onChange(of: inputText) { _, text in
            if text.isEmpty { source = "text" }
        }
        #if DEBUG
        .task {
            if result == nil, SnapLingoApp.isDemoPreview, ProcessInfo.processInfo.arguments.contains("-expressionFixture") {
                inputText = "杯垫、杯套，还有搅拌咖啡的棒子怎么说？"
                resultInput = inputText
                result = ExpressionSuggestions(items: [
                    ExpressionSuggestion(phrase: "coaster", meaning: "杯垫", example: "Use a coaster.", translation: "用个杯垫。", note: "", scene: "housing"),
                    ExpressionSuggestion(phrase: "cup sleeve", meaning: "杯套", example: "A cup sleeve keeps your hands cool.", translation: "杯套可以防烫。", note: "", scene: "restaurant"),
                    ExpressionSuggestion(phrase: "stirrer", meaning: "搅拌棒", example: "Use a stirrer.", translation: "用根搅拌棒。", note: "", scene: "restaurant")
                ], notice: "")
            }
        }
        #endif
        .onDisappear {
            recordingTask?.cancel()
            task?.cancel()
            recording = false
            Task { await recorder.cancel() }
        }
    }
    private var canCollect: Bool {
        !busy && !preparing && !recording && inputText == resultInput && tone == resultTone
    }

    private func startRecording() {
        preparing = true
        recordingError = nil
        recordingTask = Task {
            do {
                try await recorder.start(native: .english, only: locale)
                try Task.checkCancellation()
                preparing = false
                recording = true
                try await Task.sleep(for: .seconds(50))
                stopRecording()
            } catch is CancellationError {
                preparing = false
            } catch {
                recordingError = error.localizedDescription
                preparing = false
            }
        }
    }

    private func stopRecording() {
        recordingTask?.cancel()
        recording = false
        preparing = true
        recordingTask = Task {
            let heard = await recorder.stop().english
            defer { preparing = false }
            guard !Task.isCancelled else { return }
            if heard.isEmpty {
                recordingError = String(localized: "没听清，请再说一次。")
            } else {
                inputText += (inputText.isEmpty ? "" : " ") + heard
                source = "speech"
            }
        }
    }

    private func generate() {
        let input = inputText, requestedTone = tone, inputSource = source
        let language = UserSettings.current(in: context).nativeLanguage
        busy = true; message = nil
        task = Task { @MainActor in
            defer { busy = false }
            do {
                let value = try await ClaudeAPIService.shared.suggestExpressions(input, tone: requestedTone, language: language)
                try Task.checkCancellation()
                result = value; resultInput = input; resultSource = inputSource; resultTone = requestedTone
                recordID = UUID(); saved = []; selected = []; receipt = nil
            } catch is CancellationError {} catch { message = error.localizedDescription }
        }
    }
    private func collect(_ indices: Set<Int>) {
        guard let result, canCollect else { return }
        let targets = indices.subtracting(saved).filter { result.items.indices.contains($0) }
        guard !targets.isEmpty else { return }
        selected = targets
        do {
            receipt = try RecordLibrary.collect(targets.sorted().map { result.items[$0] }, recordID: recordID,
                                                input: resultInput, source: resultSource, container: context.container)
            StudyReminder.refresh(context: context)
            lastIndices = targets; saved.formUnion(targets); selected = []
            message = String(localized: "已收下 \(targets.count) 个词")
        } catch { message = error.localizedDescription }
    }
    private func undo() {
        guard let receipt else { return }
        do {
            try RecordLibrary.undo(receipt, container: context.container)
            StudyReminder.refresh(context: context)
            saved.subtract(lastIndices); self.receipt = nil; message = String(localized: "已撤销这次收下")
        } catch { message = error.localizedDescription }
    }
    private func addToFolder(_ folder: WordFolder) {
        do {
            let transaction = ModelContext(context.container)
            guard let record = try transaction.fetch(FetchDescriptor<LearningRecord>()).first(where: { $0.id == recordID }),
                  let target = try transaction.fetch(FetchDescriptor<WordFolder>()).first(where: { $0.id == folder.id }) else { return }
            let ids = Set(target.words.map(\.id))
            target.words.append(contentsOf: record.words.filter { !ids.contains($0.id) })
            record.folderID = target.id
            target.lastUsedAt = Date(); try transaction.save()
            message = String(localized: "已放入“\(folder.name)”"); receipt = nil
        } catch { message = error.localizedDescription }
    }
}
