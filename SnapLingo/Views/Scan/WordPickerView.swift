//
//  WordPickerView.swift
//  SnapLingo
//

import SwiftUI
import SwiftData

/// 选词页：照片上点词 + 按水平分组的推荐列表。「说一说」也用这一页，只是顶上没有照片、换成说的原话
struct WordPickerView: View {
    private enum Mode {
        case new(WordLibrary.ScanDraft)
        case existing(Scan)
        case voice(WordLibrary.VoiceDraft)
    }

    private let mode: Mode
    private var onReview: ((StudyScope) -> Void)?
    private let onRetake: (() -> Void)?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppCoordinator.self) private var coordinator

    @State private var candidates: [WordCandidate] = []
    @State private var classified: [ClassifiedCandidate] = []
    @State private var selected: Set<String> = []
    @State private var queuedCount = 0
    @State private var markedKnown: Set<String> = []
    @State private var editingCandidate: WordCandidate?
    @State private var meaningCandidate: WordCandidate?
    @State private var saveFailed = false
    @State private var tokenMap: [Int: String] = [:]
    @State private var savedKeys: Set<String> = []
    @State private var previousSightings: [PreviousSighting] = []
    @State private var title = ""
    @State private var scene: SceneType = .general
    @Query(sort: \WordFolder.lastUsedAt, order: .reverse) private var folders: [WordFolder]
    /// 保存时把这次选的词放进这些文件夹
    @State private var selectedFolders: Set<UUID> = []
    @State private var choosingCategory = false
    @State private var creatingFolder = false
    @State private var level: CEFRLevel = .b1
    @State private var prepared = false
    @State private var savedCount: Int?
    /// 拍照的街区：一进选词页就开始定位（相机现拍、有权限时），保存后补到场景上
    @State private var placeTask: Task<ScanPlace?, Never>?
    /// 第一次拍完照：问一句要不要记下地点
    @State private var offeringLocation = false
    /// 新拍的照片还没保存就点关闭：先确认
    @State private var confirmingDiscard = false

    init(draft: WordLibrary.ScanDraft, onRetake: @escaping () -> Void) {
        self.mode = .new(draft)
        self.onRetake = onRetake
    }

    init(sample: SampleScene, language: NativeLanguage, onReview: @escaping (StudyScope) -> Void) {
        self.mode = .new(sample.draft(language: language))
        self.onReview = onReview
        self.onRetake = nil
    }

    init(existingScan: Scan) {
        self.mode = .existing(existingScan)
        self.onRetake = nil
    }

    /// 说一说：在词库的语音面板里打开，保存或关闭时关掉的是那个面板
    init(voice draft: WordLibrary.VoiceDraft, onRetake: @escaping () -> Void) {
        self.mode = .voice(draft)
        self.onRetake = onRetake
    }

    /// 新场景（拍照或说一说）；再选几个词时是 false
    private var isNewScan: Bool {
        if case .existing = mode { return false }
        return true
    }

    private var isVoice: Bool {
        if case .voice = mode { return true }
        return false
    }

    /// 关掉整个流程：拍照是全屏的相机流程，说一说是词库里的面板
    private func close() {
        if isVoice { dismiss() } else { coordinator.showingScan = false }
    }

    private var image: UIImage? {
        switch mode {
        case .new(let draft): draft.image
        case .existing(let scan): scan.fullImage
        case .voice: nil
        }
    }

    private var tokens: [OCRToken] {
        switch mode {
        case .new(let draft): draft.ocr.tokens
        case .existing(let scan): scan.tokens
        case .voice: []
        }
    }

    private var aiError: String? {
        if case .new(let draft) = mode { return draft.aiError }
        return nil
    }

    private var newSelectionCount: Int {
        selected.subtracting(savedKeys).count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                photo
                if case .voice(let draft) = mode {
                    TranscriptCard(text: draft.transcript)
                        .padding(.top, Spacing.xs)
                }
                if let aiError {
                    Text("😕 \(aiError)。你可以直接点照片上的词来添加。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .card()
                }
                if isNewScan {
                    sceneCard
                    PreviousSightingsView(sightings: previousSightings)
                    if offeringLocation {
                        LocationOfferCard {
                            withAnimation(.smooth) { offeringLocation = false }
                            Task {
                                if await PlaceLocator.shared.requestPermission() { startLocating() }
                            }
                        } onDecline: {
                            PlaceLocator.shared.markAsked()
                            withAnimation(.smooth) { offeringLocation = false }
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                if onReview == nil && classified.contains(where: { $0.group != .saved }) {
                    Text("长按单词可标记「我已认识」")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(CandidateGroup.allCases) { group in
                    let items = classified.filter { $0.group == group }
                    if !items.isEmpty {
                        groupSection(group, items: items)
                    }
                }
                if prepared && classified.isEmpty && aiError == nil {
                    ContentUnavailableView("没有挑出单词", systemImage: "text.magnifyingglass", description: Text("点照片上的词，把想学的加进来。"))
                }
                if onReview == nil {
                    FolderPickerRow(folders: folders, selected: $selectedFolders) { creatingFolder = true }
                        .card(padding: Spacing.md)
                }
            }
            .padding(.horizontal, Spacing.lg)
            .padding(.bottom, Spacing.lg)
        }
        .background(PaperBackground())
        .safeAreaBar(edge: .bottom) { bottomBar }
        .navigationTitle(onReview != nil ? "示例" : (isNewScan ? "选词" : "再选几个词"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .overlay {
            if let savedCount {
                SavedHUD(count: savedCount, queued: queuedCount)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .sensoryFeedback(.success, trigger: savedCount) { _, new in new != nil }
        .task { prepare() }
        .alert("保存失败，请重试", isPresented: $saveFailed) {
            Button("好", role: .cancel) {}
        }
        .sheet(item: $editingCandidate) { original in
            CandidateSpellingEditor(
                candidate: original,
                occupied: savedKeys.union(candidates.map(\.key).filter { $0 != original.key })
            ) { corrected in
                replace(original, with: corrected)
            }
        }
        .sheet(item: $meaningCandidate) { candidate in
            CandidateMeaningView(candidate: candidate)
        }
        .sheet(isPresented: $choosingCategory) {
            CategoryPickerSheet(selection: $scene)
        }
        .sheet(isPresented: $creatingFolder) {
            FolderEditorView { folder in
                selectedFolders.insert(folder.id)
            }
        }
    }

    // MARK: - 照片

    @ViewBuilder
    private var photo: some View {
        if let image {
            PhotoWordOverlay(image: image, tokens: tokens, highlight: highlight, onTap: tap)
                .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
                .padding(8)
                .background(Theme.card, in: .rect(cornerRadius: Radius.hero, style: .continuous))
                .softShadow()
                .overlay(alignment: .bottomLeading) {
                    if !tokens.isEmpty {
                        Text("👆 点照片上的词也能加入")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, Spacing.sm)
                            .padding(.vertical, 7)
                            .background(Theme.card, in: .capsule)
                            .softShadow()
                            .padding(Spacing.md)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, Spacing.xs)
        }
    }

    private var sceneCard: some View {
        HStack(spacing: Spacing.sm) {
            // 点图标改分类
            Button { choosingCategory = true } label: {
                IconImage(name: scene.iconName, size: 34)
                    .frame(width: 52, height: 52)
                    .background(scene.pastel, in: .rect(cornerRadius: 16, style: .continuous))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "chevron.down.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.homeInk, Theme.card)
                            .offset(x: 4, y: 4)
                    }
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("分类：\(scene.displayName)")
            VStack(alignment: .leading, spacing: 4) {
                TextField("给这个场景起个名字", text: $title)
                    .font(.title3.weight(.heavy))
                    .submitLabel(.done)
                HStack(spacing: 6) {
                    Text(scene.displayName)
                    Text("·")
                    Text("你的水平：\(level.displayName)")
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            }
        }
        .card(padding: Spacing.sm + 2)
    }

    // MARK: - 分组

    private func groupSection(_ group: CandidateGroup, items: [ClassifiedCandidate]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            SectionHeader(title: LocalizedStringKey(group.title), emoji: group.emoji, subtitle: subtitle(for: group)) {
                if group == .recommended || group == .advanced || group == .known {
                    let keys = Set(items.map(\.id))
                    let allOn = keys.isSubset(of: selected)
                    Button(allOn ? "全不选" : "全选") {
                        withAnimation(.snappy) {
                            if allOn { selected.subtract(keys) } else { markedKnown.subtract(keys); selected.formUnion(keys) }
                        }
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.brand)
                }
            }
            FlowLayout(spacing: Spacing.xs) {
                ForEach(items) { item in
                    CandidateChip(
                        candidate: item.candidate,
                        isSelected: selected.contains(item.id),
                        isSaved: group == .saved,
                        markedKnown: markedKnown.contains(item.id)
                    ) {
                        if group == .saved { showMeaning(item.candidate) }
                        else { toggle(item.id) }
                    }
                    .contextMenu {
                        Button { SpeechService.shared.speak(item.candidate.displayWord) } label: {
                            Label("听发音", systemImage: "speaker.wave.2")
                        }
                        Button { showMeaning(item.candidate) } label: {
                            Label("看释义", systemImage: "text.book.closed")
                        }
                        if group != .saved && item.candidate.sampleExample == nil {
                            Button { editingCandidate = item.candidate } label: {
                                Label("修改拼写", systemImage: "pencil")
                            }
                        }
                        if group != .saved && onReview == nil {
                            Button {
                                if markedKnown.contains(item.id) {
                                    markedKnown.remove(item.id)
                                } else {
                                    selected.remove(item.id)
                                    markedKnown.insert(item.id)
                                }
                            } label: {
                                if markedKnown.contains(item.id) {
                                    Label("取消已会标记", systemImage: "arrow.uturn.backward")
                                } else {
                                    Label("我已认识", systemImage: "checkmark.seal")
                                }
                            }
                        }
                        if group != .saved {
                            Button {
                                selected.remove(item.id)
                                markedKnown.remove(item.id)
                            } label: {
                                Label("不感兴趣", systemImage: "minus.circle")
                            }
                        }
                    }
                }
            }
        }
    }

    private func showMeaning(_ candidate: WordCandidate) {
        var detail = candidate
        if savedKeys.contains(candidate.key),
           let word = StudyStore.words(context).first(where: { $0.normalizedForm == candidate.key }),
           !word.meaning.isEmpty {
            detail.gloss = word.meaning
        }
        meaningCandidate = detail
    }

    private func replace(_ original: WordCandidate, with corrected: WordCandidate) {
        guard !savedKeys.contains(original.key),
              let index = candidates.firstIndex(of: original),
              let row = classified.firstIndex(where: { $0.id == original.key }) else { return }
        candidates[index] = corrected
        classified[row].candidate = corrected
        markedKnown.remove(original.key)
        selected.remove(original.key)
        selected.insert(corrected.key)
        buildTokenMap()
    }

    private func subtitle(for group: CandidateGroup) -> LocalizedStringKey {
        switch group {
        case .recommended:
            return "和你的水平差不多或稍难一点，现在学正合适"
        case .advanced: return "比你现在的水平难一些"
        case .known: return "没选的词只会跳过"
        case .saved: return "会把这个场景加到它们的记忆里"
        }
    }

    // MARK: - 底栏

    private var bottomBar: some View {
        VStack(spacing: 6) {
            if onReview != nil && prepared && classified.allSatisfy({ $0.group == .saved }) {
                PrimaryButton(title: "开始复习", symbol: "play.fill") {
                    let keys = Set(classified.map(\.id))
                    onReview?(.words(StudyStore.words(context).filter { keys.contains($0.normalizedForm) }.map(\.id)))
                }
            } else if newSelectionCount == 0 && markedKnown.isEmpty {
                let allSaved = !classified.isEmpty && classified.allSatisfy { $0.group == .saved }
                Text(allSaved ? "已在词库" : "选择要加入的词")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                if isNewScan && onReview == nil {
                    Button("只保存场景") { save() }
                        .frame(minHeight: 44)
                        .disabled(!prepared || savedCount != nil)
                }
            } else {
                PrimaryButton(title: saveTitle, symbol: "checkmark") { save() }
                    .disabled(!prepared || savedCount != nil)
                if onReview == nil && newSelectionCount > 0 {
                    Text("新词会先放进待学，按每日计划慢慢学")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, Spacing.lg)
        .padding(.top, Spacing.xs)
        .padding(.bottom, Spacing.xs)
    }

    private var saveTitle: LocalizedStringKey {
        if onReview != nil { return "保存并复习（\(newSelectionCount)）" }
        if newSelectionCount == 0 { return isNewScan ? "保存场景和标记" : "保存标记" }
        return "保存 \(newSelectionCount) 个词"
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let onRetake {
            ToolbarItem(placement: .topBarLeading) {
                Button(isVoice ? "重说" : "重拍", systemImage: "arrow.counterclockwise", action: onRetake)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("关闭", systemImage: "xmark") {
                    if savedCount == nil { confirmingDiscard = true } else { close() }
                }
                .confirmationDialog(isVoice ? "放弃这些词？" : "放弃这张照片？", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                    Button("放弃", role: .destructive) { close() }
                    Button("继续选词", role: .cancel) {}
                } message: {
                    Text("还没保存，选好的词不会加进词库。")
                }
            }
        } else {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
            }
        }
    }

    // MARK: - 逻辑

    private func prepare() {
        guard !prepared else { return }
        let settings = UserSettings.current(in: context)
        level = settings.level
        let library = StudyStore.words(context)
        savedKeys = Set(library.map(\.normalizedForm))

        switch mode {
        case .new(let draft):
            if draft.fromCamera {
                if PlaceLocator.shared.isAuthorized {
                    startLocating()
                } else if PlaceLocator.shared.shouldOffer {
                    offeringLocation = true
                }
            }
            candidates = draft.extraction?.candidates ?? []
            title = draft.extraction?.title ?? ""
            scene = draft.extraction?.scene ?? .general
            if onReview == nil {
                // Some saved words are visible in OCR but absent from the AI selection.
                let extra = PreviousSighting.ocrMatches(words: library, tokens: tokens, candidates: candidates)
                candidates.append(contentsOf: extra)
                previousSightings = PreviousSighting.matches(words: library, candidates: candidates)
            }
        case .existing(let scan):
            candidates = scan.candidates
        case .voice(let draft):
            candidates = draft.extraction.candidates
            title = draft.extraction.title
            scene = draft.extraction.scene
        }

        if onReview != nil {
            classified = candidates.map { candidate in
                let saved = savedKeys.contains(candidate.key)
                return ClassifiedCandidate(candidate: candidate, group: saved ? .saved : .recommended, preselected: !saved)
            }
        } else {
            classified = LevelService.classify(
                candidates,
                level: level,
                familiarity: LevelService.familiarityMap(in: context),
                savedKeys: savedKeys
            )
        }
        selected = Set(classified.filter(\.preselected).map(\.id))
        buildTokenMap()
        prepared = true
    }

    /// 照片上的每个词对应到哪个候选词
    private func buildTokenMap() {
        var surface: [String: String] = [:]
        for candidate in candidates {
            surface[candidate.key] = candidate.key
            surface[candidate.word.normalizedWordKey] = candidate.key
            // 词组的每个词也指向这个候选词（单独的同名候选词优先）
            for part in candidate.word.split(separator: " ") {
                let key = String(part).normalizedWordKey
                if surface[key] == nil { surface[key] = candidate.key }
            }
        }
        let lemmas = WordLibrary.lemmas(of: tokens.map(\.text))
        var map: [Int: String] = [:]
        for (token, lemma) in zip(tokens, lemmas) {
            if let key = surface[token.key] ?? surface[lemma] {
                map[token.id] = key
            } else if savedKeys.contains(lemma) {
                map[token.id] = lemma
            }
        }
        tokenMap = map
    }

    private func highlight(_ token: OCRToken) -> TokenHighlight {
        guard let key = tokenMap[token.id] else { return .none }
        if savedKeys.contains(key) { return .saved }
        return selected.contains(key) ? .selected : .candidate
    }

    private func toggle(_ key: String) {
        guard !savedKeys.contains(key) else { return }
        withAnimation(.snappy(duration: 0.2)) {
            markedKnown.remove(key)
            if selected.contains(key) { selected.remove(key) } else { selected.insert(key) }
        }
    }

    private func tap(_ token: OCRToken) {
        if let key = tokenMap[token.id] {
            toggle(key)
            return
        }
        let lemma = WordLibrary.lemma(of: token.text)
        let candidate = WordCandidate(word: token.text, lemma: lemma, partOfSpeech: "", cefrRaw: 0, gloss: "", pickedFromPhoto: true)
        guard !candidate.key.isEmpty else { return }
        for other in tokens where other.key == token.key {
            tokenMap[other.id] = candidate.key
        }
        if classified.contains(where: { $0.id == candidate.key }) {
            toggle(candidate.key)
            return
        }
        withAnimation(.snappy) {
            candidates.append(candidate)
            classified.insert(ClassifiedCandidate(candidate: candidate, group: .recommended, preselected: true), at: 0)
            selected.insert(candidate.key)
        }
    }

    private func save() {
        do {
            if let onReview, case .new(let draft) = mode {
                // Isolate the sample write so a failed save can be retried without duplicate scenes.
                let writer = ModelContext(context.container)
                let scan = try WordLibrary.saveNewScan(draft: draft, title: title, scene: scene,
                                                       candidates: candidates, selectedKeys: selected, context: writer)
                onReview(.scan(scan.id))
                return
            }
            try saveSelection()
        } catch {
            saveFailed = true
        }
    }

    private func saveSelection() throws {
        // 已在词库的词：把这个场景也关联上，作为新的记忆线索
        let linkKeys = selected.union(classified.filter { $0.group == .saved }.map(\.id))
        let count = newSelectionCount

        switch mode {
        case .new(let draft):
            let scan = try WordLibrary.saveNewScan(
                draft: draft,
                title: title,
                placeName: draft.extraction?.place ?? "",
                scene: scene,
                candidates: candidates,
                selectedKeys: linkKeys,
                context: context
            )
            if let placeTask {
                let context = context
                Task { if let place = await placeTask.value { WordLibrary.setPlace(place, on: scan, context: context) } }
            }
        case .existing(let scan):
            try WordLibrary.addWords(candidates.filter { linkKeys.contains($0.key) }, to: scan, context: context)
            scan.candidates = candidates
        case .voice(let draft):
            try WordLibrary.saveVoiceScene(
                title: title,
                placeName: draft.extraction.place,
                scene: scene,
                transcript: draft.transcript,
                candidates: candidates,
                selectedKeys: linkKeys,
                context: context
            )
        }

        try WordLibrary.fileSelectedWords(selected.subtracting(savedKeys), in: selectedFolders, context: context)

        LevelService.recordKnown(markedKnown, in: context)
        try context.save()
        if count > 0 {
            let words = StudyStore.words(context)
            let plan = StudyStore.plan(settings: UserSettings.current(in: context), words: words,
                                       logs: StudyStore.logs(since: Calendar.current.startOfDay(for: Date()), context))
            let today = Set(plan.newIDs)
            queuedCount = words.filter { selected.contains($0.normalizedForm) && !today.contains($0.id) }.count
        }
        ExplanationQueue.shared.run(context: context)
        StudyReminder.refresh(context: context)

        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { savedCount = count }
        Task {
            try? await Task.sleep(for: .seconds(1.1))
            if isNewScan {
                // 回首页看新场景
                coordinator.selectedTab = .home
                close()
            } else {
                dismiss()
            }
        }
    }

    private func startLocating() {
        guard placeTask == nil else { return }
        placeTask = Task { await PlaceLocator.shared.currentPlace() }
    }
}

// MARK: - 要不要记下地点

/// 第一次拍完照时出现一次：先说清楚用来干嘛，用户点「好」才弹系统授权
private struct LocationOfferCard: View {
    var onAllow: () -> Void
    var onDecline: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.brand)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text("记下你在哪里碰到这些词？")
                        .font(.subheadline.weight(.heavy))
                    Text("首页会写成「在 Ponsonby 的咖啡店」，更容易想起来。地点只存在手机上，不会发给 AI。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                Button(action: onDecline) {
                    Text("不用了")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Theme.insetFill, in: .capsule)
                }
                Button(action: onAllow) {
                    Text("好，记下地点")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.onInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Theme.ink, in: .capsule)
                }
            }
            .buttonStyle(.pressable)
        }
        .foregroundStyle(Theme.ink)
        .card(padding: Spacing.md)
    }
}

// MARK: - 说一说的原话

private struct TranscriptCard: View {
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "waveform")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.homeInk)
                .frame(width: 34, height: 34)
                .background(Theme.streakFill, in: .circle)
            VStack(alignment: .leading, spacing: 3) {
                Text("你说的")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(.secondary)
                Text(verbatim: "“\(text)”")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .card(padding: Spacing.md)
    }
}

// MARK: - 候选词芯片

private struct CandidateChip: View {
    var candidate: WordCandidate
    var isSelected: Bool
    var isSaved: Bool
    var markedKnown: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                // 图标宽度固定，选中时不会挤动其他芯片
                Image(systemName: markedKnown ? "checkmark.seal.fill" : (isSaved ? "tray.full.fill" : (isSelected ? "checkmark.circle.fill" : "plus.circle")))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected && !isSaved ? Color.white : Theme.ink.opacity(0.35))
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    Text(candidate.displayWord)
                        .font(.word(17, weight: .bold))
                    if markedKnown {
                        Text("我已认识").font(.caption2.weight(.semibold))
                    } else if !candidate.gloss.isEmpty {
                        Text(candidate.gloss)
                            .font(.caption2.weight(.semibold))
                            .opacity(0.75)
                    } else if candidate.pickedFromPhoto {
                        Text("从照片点选")
                            .font(.caption2.weight(.semibold))
                            .opacity(0.75)
                    }
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .padding(.vertical, 9)
            .foregroundStyle(isSelected && !isSaved ? Color.white : Theme.ink)
            .background(background, in: .capsule)
            .overlay(Capsule().strokeBorder(isSelected || isSaved ? .clear : Theme.hairline))
            .softShadow(isSelected && !isSaved ? 0.8 : 0.4)
            .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .opacity(isSaved ? 0.65 : 1)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var background: Color {
        if isSaved { return Theme.insetFill }
        return isSelected ? Theme.brand : Theme.card
    }
}

extension CandidateGroup {
    var emoji: String {
        switch self {
        case .recommended: "✨"
        case .advanced:    "🔥"
        case .known:       "👌"
        case .saved:       "📥"
        }
    }
}

// MARK: - 保存成功

private struct SavedHUD: View {
    var count: Int
    var queued: Int
    @State private var pop = false

    var body: some View {
        VStack(spacing: Spacing.sm) {
            Text("🎉")
                .font(.system(size: 60))
                .scaleEffect(pop ? 1 : 0.4)
            Text(count > 0 ? "已保存 \(count) 个词" : "已保存")
                .font(.title3.weight(.heavy))
            if count > 0 {
                Text("今日计划 \(count - queued) · 排队中 \(queued)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(Spacing.xl)
        .background(Theme.card, in: .rect(cornerRadius: Radius.hero, style: .continuous))
        .softShadow(2)
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.5)) { pop = true }
        }
    }
}
