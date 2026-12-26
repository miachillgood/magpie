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
    @Environment(\.pickle) private var pickle
    @Namespace private var marker

    private static let tones = ["日常自然", "更礼貌", "更随意"]

    /// 可以用哪种话来问
    private var languages: [(code: String, name: String)] {
        [("zh-CN", String(localized: "普通话")), ("zh-HK", String(localized: "粤语")), ("en-NZ", "English")]
            + [NativeLanguage.traditionalChinese, .japanese, .korean, .spanish, .portuguese].compactMap { language in
                VoiceRecorder.speechLocale(for: language).map { ($0.identifier, language.endonym) }
            }
    }

    private var trimmedInput: String { inputText.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PickleTitle(text: String(localized: "sayit.title", defaultValue: "这个**怎么说？**", comment: "Entry on the home page to ask how to say something in English. The part inside ** ** is handwritten"))
                    .foregroundStyle(pickle.ink)
                    .padding(.horizontal, 24)
                if let result { answer(result) } else { question }
            }
            .padding(.bottom, 24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(pickle.block.ignoresSafeArea())
        .pickleBottomBar(over: pickle.block) { bottomBar }
        .animation(.smooth(duration: 0.35), value: result == nil)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if result == nil {
                    Menu {
                        Picker("说话语言", selection: $locale) {
                            ForEach(languages, id: \.code) { language in
                                Text(language.name).tag(language.code)
                            }
                        }
                    } label: {
                        Text(languages.first { $0.code == locale }?.name ?? "English")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(pickle.ink)
                    }
                    .disabled(recording || preparing)
                    .accessibilityLabel("说话语言")
                } else {
                    Button("再问一个", systemImage: "square.and.pencil") { askAgain() }
                        .tint(pickle.ink)
                }
            }
        }
        .sheet(isPresented: $consent) {
            ScrollView {
                AIConsentView(onAgree: { AIConsent.grant(context: context); consent = false; generate() },
                              onDecline: { consent = false }, forExpressions: true)
            }
        }
        .sheet(isPresented: $creatingFolder) { FolderEditorView { addToFolder($0) } }
        .sensoryFeedback(.selection, trigger: tone)
        .sensoryFeedback(.impact(weight: .medium), trigger: recording)
        .sensoryFeedback(.success, trigger: saved) { old, new in new.count > old.count }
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
        .task { fillDemo() }
        #endif
        .onDisappear {
            recordingTask?.cancel()
            task?.cancel()
            recording = false
            Task { await recorder.cancel() }
        }
    }

    // MARK: - 先讲你想说的

    private var question: some View {
        VStack(alignment: .leading, spacing: 0) {
            PickleVoice(speaking: recording || busy)
                .padding(.top, 14)

            TextField("例如：杯子下面的垫子，还有套在杯子外面的纸圈。", text: $inputText, axis: .vertical)
                .font(.title2.weight(.medium))
                .foregroundStyle(pickle.ink)
                .lineLimit(2...8)
                .focused($editing)
                .disabled(busy || preparing || recording)
                .accessibilityLabel("描述或输入你想表达的意思")
                .padding(.horizontal, 24)
                .padding(.top, 18)

            if recording, !recorder.english.isEmpty {
                Text(recorder.english)
                    .font(.title3)
                    .foregroundStyle(pickle.muted)
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
            }

            tonePicker { tone = $0 }
                .disabled(busy)
                .padding(.top, 18)

            Group {
                if let error = recordingError { Text(error).foregroundStyle(Theme.danger) }
                if inputText.count > 2000 { Text("请分次描述，每次最多 2000 字。").foregroundStyle(Theme.danger) }
            }
            .font(.callout)
            .padding(.horizontal, 24)
            .padding(.top, 12)
        }
    }

    private func tonePicker(onPick: @escaping (String) -> Void) -> some View {
        HStack(spacing: 34) {
            ForEach(Self.tones, id: \.self) { option in
                let isSelected = tone == option
                Button {
                    withAnimation(.snappy(duration: 0.3)) { onPick(option) }
                } label: {
                    Text(LocalizedStringKey(option))
                        .font(.body.weight(.medium))
                        .foregroundStyle(isSelected ? pickle.onAccent : pickle.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .marked(isSelected, color: pickle.accent, in: marker)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 33)
    }

    // MARK: - 再给答案

    private func answer(_ result: ExpressionSuggestions) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "“\(resultInput)”")
                .font(.title3.weight(.medium))
                .foregroundStyle(pickle.ink)
                .padding(.horizontal, 24)
                .padding(.top, 8)

            PickleVoice(speaking: busy || SpeechService.shared.speakingText != nil)
                .padding(.top, 14)

            tonePicker { option in
                guard option != tone else { return }
                tone = option
                generate()
            }
            .disabled(busy)
            .padding(.top, 14)

            if let first = result.items.first {
                VStack(alignment: .leading, spacing: 10) {
                    Text(verbatim: "“\(first.phrase)”")
                        .font(PickleFont.italic(for: first.phrase, size: first.phrase.count > 44 ? 34 : 46))
                        .kerning(-1)
                        .foregroundStyle(pickle.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Text(first.note.isEmpty ? first.meaning : first.note)
                        .font(.callout)
                        .foregroundStyle(pickle.muted)
                }
                .opacity(busy ? 0.35 : 1)
                .padding(.horizontal, 24)
                .padding(.top, 18)
            }
            if !result.notice.isEmpty {
                Text(result.notice).font(.callout).foregroundStyle(pickle.muted)
                    .padding(.horizontal, 24).padding(.top, 12)
            }
            if result.items.count > 1 {
                Text("还可以这样说")
                    .font(.headline)
                    .foregroundStyle(pickle.ink)
                    .padding(.horizontal, 24)
                    .padding(.top, 30)
                ExpressionCards(items: result.items, saved: saved, selected: $selected,
                                enabled: canCollect, skipping: 1, onCollect: collect)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
            }
            if !saved.isEmpty {
                Menu("放入词夹", systemImage: "folder") {
                    ForEach(folders) { folder in Button(folder.name) { addToFolder(folder) } }
                    Button("新建词夹", systemImage: "plus") { creatingFolder = true }
                }
                .tint(pickle.ink)
                .padding(.horizontal, 24)
                .padding(.top, 18)
            }
        }
    }

    // MARK: - 底部

    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: 12) {
            if let message {
                HStack {
                    Text(message).font(.callout).accessibilityAddTraits(.updatesFrequently)
                    Spacer(minLength: 8)
                    if !selected.isEmpty {
                        Button("重试保存") { collect(selected) }.disabled(!canCollect)
                    } else if receipt != nil { Button("撤销", action: undo) }
                }
                .foregroundStyle(pickle.ink)
                .tint(pickle.line)
                .padding(.horizontal, 18)
                .frame(minHeight: 48)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal, 20)
            }
            if let first = result?.items.first {
                HStack(spacing: 0) {
                    PickleSpeakButton(text: first.phrase)
                        .padding(7)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
                        .padding(.leading, 20)
                        .padding(.bottom, 8)
                    PickleBottomButton(
                        title: saved.contains(0) ? String(localized: "已收下") : String(localized: "收下这句", comment: "Button: save the suggested English phrase to the library"),
                        symbol: saved.contains(0) ? "checkmark" : "plus"
                    ) { collect([0]) }
                        .disabled(!canCollect || saved.contains(0))
                        .padding(.leading, -10)
                }
            } else {
                if !editing { micButton }
                PickleBottomButton(
                    title: busy ? String(localized: "正在找合适的说法…") : String(localized: "找个说法"),
                    symbol: busy ? "ellipsis" : "arrow.right"
                ) {
                    editing = false
                    if AIConsent.isGranted { generate() } else { consent = true }
                }
                .disabled(busy || preparing || recording || trimmedInput.isEmpty || inputText.count > 2000)
                if !editing {
                    Text("生成时会将输入或修订后的文字发送给 Anthropic Claude。")
                        .font(.footnote)
                        .foregroundStyle(pickle.muted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.top, -10)
                }
            }
        }
        .padding(.bottom, 4)
    }

    private var micButton: some View {
        Button {
            editing = false
            if recording { stopRecording() } else { startRecording() }
        } label: {
            ZStack {
                if preparing { ProgressView().tint(pickle.onAccent) } else {
                    Image(systemName: recording ? "stop.fill" : "mic")
                        .font(.system(size: 28, weight: .medium))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(pickle.onAccent)
                }
            }
            .frame(width: 80, height: 80)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(pickle.accent).interactive(), in: .circle)
        .disabled(preparing || busy)
        .accessibilityLabel(recording ? "停止录音" : "说一说")
        .accessibilityHint("每次最多录音 50 秒，不保存音频。")
    }

    private func askAgain() {
        task?.cancel()
        result = nil
        message = nil
        inputText = ""
        saved = []
        selected = []
        receipt = nil
    }

    #if DEBUG
    /// 截图用：-screen say 填好问题；-screen sayresult 直接看答案
    private func fillDemo() {
        let arguments = ProcessInfo.processInfo.arguments
        guard result == nil, SnapLingoApp.isDemoPreview,
              let index = arguments.firstIndex(of: "-screen"), index + 1 < arguments.count else { return }
        if arguments[index + 1] == "say" { inputText = "这个能帮我打包吗？" }
        if arguments[index + 1] == "sayresult" {
            inputText = "这个能帮我打包吗？"
            resultInput = inputText
            result = ExpressionSuggestions(items: [
                ExpressionSuggestion(phrase: "Can I get this to go?", meaning: "这个能帮我打包吗？", example: "Can I get this to go?", translation: "这个能帮我打包吗？", note: "点单时说，吃不完想带走也能说", scene: "restaurant"),
                ExpressionSuggestion(phrase: "Could I have a takeaway box?", meaning: "能给我一个打包盒吗？", example: "Could I have a takeaway box?", translation: "能给我一个打包盒吗？", note: "", scene: "restaurant")
            ], notice: "")
        }
    }
    #endif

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
