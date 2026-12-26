//
//  WordDetailView.swift
//  SnapLingo
//

import SwiftUI
import SwiftData

struct WordDetailView: View {
    @Environment(\.pickle) private var pickle
    @Bindable var word: VocabWord
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ReviewLog.reviewedAt, order: .reverse) private var allLogs: [ReviewLog]
    @State private var confirmingDelete = false
    @State private var choosingCategory = false
    @State private var showingConsent = false

    private var logs: [ReviewLog] { allLogs.filter { $0.wordID == word.id } }
    private var scans: [Scan] { word.scans.sorted { $0.createdAt > $1.createdAt } }
    private var scene: SceneType { SceneType.of(word) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                hero
                ExplanationCard(word: word, onEnableAI: { showingConsent = true }) {
                    word.explanationStatus = .pending
                    try? context.save()
                    ExplanationQueue.shared.run(context: context)
                }
                if scans.count > 1 || scans.contains(where: \.isVoice) {
                    seenIn
                }
                if !word.records.isEmpty {
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Text("当时怎么记下的").font(.headline)
                        ForEach(word.records.sorted { $0.createdAt > $1.createdAt }) { record in
                            NavigationLink { RecordDetailView(record: record) } label: { RecordCard(record: record) }
                                .buttonStyle(.pressable)
                        }
                    }
                }
                WordFoldersRow(word: word)
                    .card(padding: Spacing.md)
                progressCard
                actions
            }
            .padding(.horizontal, Spacing.lg)
            .padding(.bottom, 40)
        }
        .background(pickle.paper.ignoresSafeArea())
        .navigationTitle(word.word)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $choosingCategory) {
            CategoryPickerSheet(selection: Binding(get: { scene }, set: {
                WordLibrary.setCategory([word], to: $0, context: context)
            }))
        }
        .sheet(isPresented: $showingConsent) {
            AIConsentSheet()
        }
        .confirmationDialog("从词库删除“\(word.word)”？", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                let target = word
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    WordLibrary.delete(target, context: context)
                }
            }
        }
    }

    // MARK: - 头部

    private var hero: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack(spacing: Spacing.xs) {
                Button { choosingCategory = true } label: {
                    HStack(spacing: 6) {
                        IconImage(name: scene.iconName, size: 24)
                        Text(scene.displayName)
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }
                    .font(.subheadline)
                    .foregroundStyle(pickle.muted)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("修改场景分类")
                .accessibilityValue(scene.displayName)
                Spacer()
                Text(word.state.displayName)
                    .font(.subheadline)
                    .foregroundStyle(pickle.muted)
            }
            WordHeader(word: word)
            // 当时在哪里见到它的：照片裁到那个位置，用笔圈出来
            if let scan = scans.first(where: { !$0.isVoice }) {
                NavigationLink(value: scan) {
                    WordInPhotoView(word: word, scan: scan, aspectRatio: 1.5)
                        .aspectRatio(1.5, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text(scan.displayTitle))
                .padding(.top, 2)
            }
        }
        .padding(.top, Spacing.md)
        .padding(.bottom, Spacing.xs)
    }

    // MARK: - 出现过的场景

    private var seenIn: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            SectionHeader(title: scans.contains(where: \.isSamplePhoto) ? "单词来源" : "你在这些地方见过它")
            ScrollView(.horizontal) {
                HStack(spacing: Spacing.sm) {
                    ForEach(scans) { scan in
                        NavigationLink(value: scan) {
                            SceneCard(scan: scan, photoHeight: 120)
                                .frame(width: 180)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
        .padding(.top, Spacing.xs)
    }

    // MARK: - 学习进度

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            HStack {
                Text(word.state.displayName)
                    .font(.headline)
                Spacer()
                Text(nextReviewText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            if !logs.isEmpty {
                HStack(spacing: Spacing.sm) {
                    stat("\(logs.count)", "复习次数")
                    stat("\(logs.filter { $0.rating.isSuccess }.count * 100 / max(logs.count, 1))%", "记住率")
                    stat(String(localized: "\(word.intervalDays) 天", comment: "Current review interval in days"), "当前间隔")
                }
                HStack(spacing: 4) {
                    ForEach(logs.prefix(14).reversed()) { log in
                        // 实心 = 记得，空心 = 忘了
                        Circle()
                            .fill(log.rating.isSuccess ? pickle.line : .clear)
                            .strokeBorder(pickle.line, lineWidth: 1.6)
                            .frame(width: 11, height: 11)
                            .accessibilityLabel(log.rating.title)
                    }
                }
            }
        }
        .card(padding: Spacing.lg)
    }

    private func stat(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.word(27)).foregroundStyle(pickle.ink)
            Text(label).font(.caption).foregroundStyle(pickle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var nextReviewText: String {
        if word.excludedFromReview { return String(localized: "不再复习") }
        switch word.state {
        case .new: return String(localized: "还没开始学")
        default:
            let today = Calendar.current.startOfDay(for: Date())
            if word.dueDate <= today { return String(localized: "今天复习") }
            let relative = word.dueDate.formatted(.relative(presentation: .named))
            return String(localized: "下次 \(relative)", comment: "Next review, e.g. 'Next: in 3 days'")
        }
    }

    private var actions: some View {
        VStack(spacing: Spacing.sm) {
            SecondaryButton(
                title: word.excludedFromReview ? "恢复复习" : "不再复习",
                symbol: word.excludedFromReview ? "arrow.uturn.backward" : "checkmark.seal"
            ) {
                WordLibrary.setMastered(word, !word.excludedFromReview, context: context)
            }
            .sensoryFeedback(.success, trigger: word.excludedFromReview)

            Button("从词库删除", role: .destructive) {
                confirmingDelete = true
            }
            .font(.subheadline.weight(.semibold))
            .padding(.top, Spacing.xs)
        }
        .padding(.top, Spacing.xs)
    }
}

// MARK: - 单词头部（学习卡片也会复用）

struct WordHeader: View {
    var word: VocabWord
    var compact = false

    var body: some View {
        HStack(alignment: .center, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: 6) {
                Text(word.word)
                    .font(compact ? .wordTitle : .wordHero)
                    .foregroundStyle(Theme.ink)
                    .minimumScaleFactor(0.5)
                    .lineLimit(2)
                HStack(spacing: Spacing.xs) {
                    if !word.phonetic.isEmpty {
                        Text(word.phonetic)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    if !word.partOfSpeech.isEmpty {
                        Text(word.partOfSpeech)
                            .font(.subheadline.italic())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
            SpeakButton(text: word.word)
        }
    }
}

struct SpeakButton: View {
    var text: String
    var size: CGFloat = 54
    private var speech = SpeechService.shared
    @Environment(\.pickle) private var pickle

    init(text: String, size: CGFloat = 54) {
        self.text = text
        self.size = size
    }

    var body: some View {
        Button {
            speech.speak(text)
        } label: {
            Image(systemName: "speaker.wave.2")
                .font(.system(size: size * 0.38, weight: .medium))
                .symbolEffect(.variableColor.iterative, isActive: speech.isSpeaking(text))
                .foregroundStyle(pickle.ink)
                .frame(width: size, height: size)
                .background(size > 40 ? pickle.block : .clear, in: .circle)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: speech.speakingText)
        .accessibilityLabel("朗读 \(text)")
    }
}

// MARK: - 解释卡片

struct ExplanationCard: View {
    var word: VocabWord
    var onEnableAI: () -> Void
    var onRetry: () -> Void

    @AppStorage(AIConsent.storageKey) private var consentRaw = AIConsent.State.undecided.rawValue
    private var aiOn: Bool { consentRaw == AIConsent.State.granted.rawValue }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            if word.explanationStatus != .ready && !aiOn {
                if !word.gloss.isEmpty {
                    Text(word.gloss).font(.title3.weight(.semibold))
                }
                HStack {
                    Text("AI 释义已关闭")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("打开", action: onEnableAI)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.brand)
                }
            } else {
                switch word.explanationStatus {
                case .ready:
                    block(title: "释义") {
                        Text(word.meaning.isEmpty ? String(localized: "暂无释义") : word.meaning)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                    }
                    if !word.exampleSentence.isEmpty {
                        block(title: "例句") {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HighlightedText(text: word.exampleSentence, highlight: word.word)
                                        .font(.word(20))
                                    Text(word.exampleTranslation)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                SpeakButton(text: word.exampleSentence, size: 36)
                            }
                        }
                    }
                    if !word.sceneNote.isEmpty {
                        block(title: "生活小贴士") {
                            Text(word.sceneNote)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                case .pending:
                    if !word.gloss.isEmpty {
                        Text(word.gloss).font(.title3.weight(.semibold))
                    }
                    Label("正在生成详细解释…", systemImage: "sparkles")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .symbolEffect(.pulse)
                case .failed:
                    if !word.gloss.isEmpty {
                        Text(word.gloss).font(.title3.weight(.semibold))
                    }
                    HStack {
                        Text("解释生成失败")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("重试", action: onRetry)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.brand)
                    }
                }
            }

            if !word.contextSnippet.isEmpty {
                block(title: "在照片里") {
                    HighlightedText(text: word.contextSnippet, highlight: word.word)
                        .font(.word(18))
                }
            }
        }
        .card(padding: Spacing.lg, radius: Radius.hero)
    }

    private func block<Content: View>(title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            content()
        }
    }
}

/// 把语境里的目标词高亮
struct HighlightedText: View {
    var text: String
    var highlight: String

    var body: some View {
        Text(attributed)
    }

    private var attributed: AttributedString {
        var result = AttributedString(text)
        let target = highlight.lowercased()
        guard !target.isEmpty else { return result }
        var searchStart = result.startIndex
        while let range = result[searchStart...].range(of: target, options: .caseInsensitive) {
            result[range].foregroundColor = PicklePalette.following(.onAccent)
            result[range].backgroundColor = PicklePalette.following(.accent)
            searchStart = range.upperBound
        }
        return result
    }
}
