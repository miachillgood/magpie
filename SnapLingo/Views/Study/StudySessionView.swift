//
//  StudySessionView.swift
//  SnapLingo
//

import SwiftUI
import SwiftData

struct StudySessionView: View {
    let request: StudyRequest

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pickle) private var pickle
    @State private var session: StudySession?

    var body: some View {
        ZStack {
            pickle.paper.ignoresSafeArea()
            if let session {
                if session.isFinished {
                    SessionCompleteView(session: session, onContinue: { continueToday() }, onMore: { learnMore() }, onDone: { finish() })
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else {
                    StudyCardsView(session: session, onClose: { finish() })
                        .transition(.opacity)
                }
            }
        }
        .animation(.smooth, value: session?.isFinished)
        .task {
            let made = StudySession.make(scope: request.scope, context: context)
            #if DEBUG
            // 截图用：-screen answer 直接翻到意思那一面
            if ProcessInfo.processInfo.arguments.contains("answer") {
                made.missedCurrent = true
                made.revealed = true
            }
            #endif
            session = made
        }
    }

    /// 今天的计划还没学完：再开一轮（从照片、某一天进来的也回到今日计划）
    private func continueToday() {
        withAnimation(.smooth) {
            session = StudySession.make(scope: .today(extraNew: 0), context: context)
        }
    }

    private func learnMore() {
        withAnimation(.smooth) {
            session = StudySession.make(scope: .today(extraNew: 5), context: context)
        }
    }

    private func finish() {
        StudyReminder.refresh(context: context)
        ExplanationQueue.shared.run(context: context)
        dismiss()
    }
}

// MARK: - 卡片学习

/// 先想一想（正面），再看意思（背面）。单词从布袋里掉出来，是同一张纸条一直留在上面
private struct StudyCardsView: View {
    @Bindable var session: StudySession
    var onClose: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.pickle) private var pickle
    /// 复习学过的词时，照片上的单词先遮住；准备好了才显示
    @State private var recall: PhotoRecall?
    @State private var preparedID: UUID?
    @State private var dropped = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if let card = session.current {
                page(card)
                    .id(card.id)
                    .transition(.push(from: .trailing))
                controls
                    .padding(.top, 10)
            }
        }
        .frame(maxWidth: 640)
        .task(id: session.current?.id) { prepare() }
        .sensoryFeedback(trigger: session.ratingCount) { _, _ in
            session.lastRating == .again ? .impact(weight: .light) : .impact(flexibility: .soft)
        }
        .sensoryFeedback(.selection, trigger: session.revealed)
    }

    private func prepare() {
        dropped = false
        guard let card = session.current else { return }
        recall = card.isNew && card.attempt == 0 ? nil : PhotoRecall(word: card.word)
        preparedID = card.id
        dropped = true
    }

    // MARK: 顶部

    private var topBar: some View {
        HStack(spacing: 10) {
            Button("结束学习", systemImage: "xmark", action: onClose)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)

            if let undo = session.pendingUndo {
                Button("撤销上次评分", systemImage: "arrow.uturn.backward") {
                    withAnimation(.smooth) { session.undoLast(context: context) }
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityValue(undo.word.word)
            }

            Spacer()

            Group {
                if session.isRetrying {
                    Text("重练 · 还剩 \(session.retriesRemaining)")
                } else {
                    Text(verbatim: "\(min(session.completedCount + 1, session.initialCount)) / \(session.initialCount)")
                        .accessibilityLabel("进度 \(session.completedCount) / \(session.initialCount)")
                }
            }
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(pickle.muted)
            .contentTransition(.numericText())
        }
        .labelStyle(.iconOnly)
        .controlSize(.large)
        .tint(pickle.ink)
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    // MARK: 一张卡

    private func page(_ card: StudySession.Card) -> some View {
        let hidesWord = !session.revealed && (preparedID != card.id || recall != nil)
        return VStack(alignment: .leading, spacing: 0) {
            if !session.revealed {
                PickleTitle(text: String(localized: "给你**一个词**", comment: "Title of a review card. The part inside ** ** is italic: A word **for you.**"), style: .serif)
                    .foregroundStyle(pickle.ink)
                    .padding(.horizontal, 24)
                    .padding(.top, 14)
                    .transition(.blurReplace)
            }
            WordSlipBag(word: hidesWord ? nil : card.word.word, appeared: dropped)
                .padding(.top, 10)

            if session.revealed {
                AnswerSide(word: card.word)
                    .transition(.blurReplace)
            } else {
                QuestionSide(word: card.word, recall: recall, isPrepared: preparedID == card.id)
                    .transition(.blurReplace)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .contentShape(.rect)
        .onTapGesture { reveal() }
        .accessibilityAction(named: session.revealed ? "看正面" : "显示释义") { reveal() }
    }

    // MARK: 按钮

    /// 先问会不会：会 / 简单直接下一张；不会就看意思，看完点“下一个”
    @ViewBuilder
    private var controls: some View {
        if session.missedCurrent {
            VStack(spacing: 2) {
                Button("重新评分") {
                    withAnimation(.smooth) {
                        session.missedCurrent = false
                        session.revealed = false
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(pickle.ink)
                .frame(minHeight: 44)
                PickleBottomButton(title: String(localized: "下一个")) {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                        session.rate(.again, context: context)
                    }
                }
            }
            .transition(.blurReplace)
        } else {
            HStack(spacing: 8) {
                ForEach(ReviewRating.buttons) { rating in
                    RatingButton(rating: rating, interval: session.previewInterval(for: rating)) {
                        choose(rating)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .transition(.blurReplace)
        }
    }

    private func choose(_ rating: ReviewRating) {
        if rating == .again {
            withAnimation(.smooth(duration: 0.4)) {
                session.missedCurrent = true
                session.revealed = true
            }
        } else {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                session.rate(rating, context: context)
            }
        }
    }

    /// 点一下可以先看一眼意思、再点回来；评分还是用下面的按钮
    private func reveal() {
        guard !session.missedCurrent else { return }
        withAnimation(.smooth(duration: 0.4)) { session.revealed.toggle() }
    }
}

// MARK: - 先想一想

private struct QuestionSide: View {
    let word: VocabWord
    var recall: PhotoRecall?
    var isPrepared: Bool

    @Environment(\.pickle) private var pickle
    @State private var showingPhoto = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            photo
                .frame(maxWidth: .infinity)
                .frame(minHeight: 120, maxHeight: 320)
                .clipShape(.rect(cornerRadius: 24, style: .continuous))
                .padding(.horizontal, 24)
                .padding(.top, 8)

            if let recall {
                VStack(alignment: .leading, spacing: 4) {
                    Text(recall.hint)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(pickle.ink)
                        .lineLimit(3)
                        .minimumScaleFactor(0.75)
                    Text("遮住的是哪个英文？", tableName: "PhotoLearning")
                        .font(.callout)
                        .foregroundStyle(pickle.muted)
                }
                .padding(.horizontal, 26)
                .padding(.top, 14)
            } else {
                HStack(spacing: 2) {
                    if !word.phonetic.isEmpty {
                        Text(word.phonetic).font(.body).foregroundStyle(pickle.ink)
                    }
                    PickleSpeakButton(text: word.word)
                    Spacer(minLength: 8)
                    place
                }
                .padding(.horizontal, 26)
                .padding(.top, 8)
                .opacity(isPrepared ? 1 : 0)
            }
        }
        .fullScreenCover(isPresented: $showingPhoto) {
            if let scan = word.latestScan { FullPhotoView(scan: scan) }
        }
    }

    @ViewBuilder
    private var photo: some View {
        if let recall {
            MaskedPhoto(prompt: recall)
        } else if let scan = word.latestScan, !scan.isVoice {
            WordInPhotoView(word: word, scan: scan, aspectRatio: 1.12)
                .opacity(isPrepared ? 1 : 0)
                .overlay(alignment: .topTrailing) {
                    Button("查看整张照片", systemImage: "arrow.up.left.and.arrow.down.right") { showingPhoto = true }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .padding(12)
                }
                .accessibilityLabel("在「\(scan.displayTitle)」里看到的词")
        } else {
            // 说一说、查词存下来的词没有照片
            PickleVoice()
                .padding(.vertical, 20)
        }
    }

    private var place: some View {
        Text(word.latestScan?.displayTitle ?? "")
            .font(.subheadline)
            .foregroundStyle(pickle.muted)
            .lineLimit(1)
    }
}

/// 照片上把要考的词遮住。照片按宽度铺满，挪到能看见遮住的地方
private struct MaskedPhoto: View {
    let prompt: PhotoRecall
    @Environment(\.pickle) private var pickle

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let image = prompt.image.size
            let scale = max(size.width / max(image.width, 1), size.height / max(image.height, 1))
            let fitted = CGSize(width: image.width * scale, height: image.height * scale)
            let focus = prompt.masks.first ?? CGRect(x: 0.5, y: 0.5, width: 0, height: 0)
            let x = min(0, max(size.width - fitted.width, size.width / 2 - focus.midX * fitted.width))
            let y = min(0, max(size.height - fitted.height, size.height / 2 - focus.midY * fitted.height))
            ZStack(alignment: .topLeading) {
                Image(uiImage: prompt.image)
                    .resizable()
                    .frame(width: fitted.width, height: fitted.height)
                ForEach(prompt.masks.indices, id: \.self) { index in
                    let rect = prompt.masks[index]
                    MarkerShape()
                        .fill(pickle.accent)
                        .frame(width: rect.width * fitted.width + 18, height: rect.height * fitted.height + 14)
                        .position(x: rect.midX * fitted.width, y: rect.midY * fitted.height)
                }
            }
            .frame(width: fitted.width, height: fitted.height)
            .offset(x: x, y: y)
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

// MARK: - 再看意思

private struct AnswerSide: View {
    let word: VocabWord

    @Environment(\.pickle) private var pickle
    @AppStorage(AIConsent.storageKey) private var consentRaw = AIConsent.State.undecided.rawValue

    private var pendingText: String {
        consentRaw == AIConsent.State.granted.rawValue
            ? String(localized: "解释还在生成中，先凭印象评分吧")
            : String(localized: "AI 释义已关闭")
    }

    /// 大字放短的意思，解释放下面一行
    private var headline: String {
        if !word.gloss.isEmpty { return word.gloss }
        if word.explanationStatus == .ready { return word.meaning.isEmpty ? String(localized: "暂无释义") : word.meaning }
        return pendingText
    }

    private var details: String {
        guard word.explanationStatus == .ready, word.meaning != headline else { return "" }
        return word.meaning
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(headline)
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(pickle.ink)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 2) {
                    if !word.phonetic.isEmpty {
                        Text(word.phonetic).font(.body).foregroundStyle(pickle.ink)
                    }
                    PickleSpeakButton(text: word.word)
                }
                .padding(.leading, word.phonetic.isEmpty ? -12 : 0)

                if !details.isEmpty {
                    Text(details)
                        .font(.callout)
                        .foregroundStyle(pickle.muted)
                        .padding(.bottom, 14)
                }

                if !word.exampleSentence.isEmpty {
                    Text(marked(word.exampleSentence))
                        .font(PickleFont.roman(for: word.exampleSentence, size: 26))
                        .foregroundStyle(pickle.ink)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(word.exampleTranslation)
                        .font(.callout)
                        .foregroundStyle(pickle.muted)
                        .padding(.top, 5)
                }

                if !word.sceneNote.isEmpty {
                    Label(word.sceneNote, systemImage: "lightbulb")
                        .font(.callout)
                        .foregroundStyle(pickle.ink)
                        .padding(.top, 14)
                }

                if let scan = word.latestScan, !scan.isVoice {
                    WordInPhotoView(word: word, scan: scan, aspectRatio: 1.5)
                        .frame(height: 220)
                        .clipShape(.rect(cornerRadius: 24, style: .continuous))
                        .padding(.top, 20)
                        .accessibilityLabel("在「\(scan.displayTitle)」里看到的词")
                    Text(scan.displayTitle)
                        .font(.subheadline)
                        .foregroundStyle(pickle.muted)
                        .padding(.top, 9)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 4)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
    }

    /// 例句里这个词用亮色标出来
    private func marked(_ sentence: String) -> AttributedString {
        var result = AttributedString(sentence)
        if let range = result.range(of: word.word, options: .caseInsensitive) {
            result[range].backgroundColor = pickle.accent
            result[range].foregroundColor = pickle.onAccent
        }
        return result
    }
}

// MARK: - 整张照片

/// 全屏看拍的那张照片，可以双指放大
private struct FullPhotoView: View {
    let scan: Scan

    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let image = scan.fullImage ?? scan.thumbnailImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(min(max(zoom * pinch, 1), 4))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .gesture(
                        MagnifyGesture()
                            .updating($pinch) { value, state, _ in state = value.magnification }
                            .onEnded { value in zoom = min(max(zoom * value.magnification, 1), 4) }
                    )
                    .onTapGesture(count: 2) { withAnimation(.smooth) { zoom = zoom > 1 ? 1 : 2.5 } }
                    .accessibilityLabel(scan.displayTitle)
            }
            CircleIconButton(symbol: "xmark", size: 40) { dismiss() }
                .padding(Spacing.lg)
                .accessibilityLabel("关闭")
        }
    }
}

private struct RatingButton: View {
    var rating: ReviewRating
    var interval: Int?
    var action: () -> Void
    @Environment(\.pickle) private var pickle

    private var hint: String {
        guard rating != .again else { return String(localized: "查看提示") }
        guard let interval else { return String(localized: "本轮练习") }
        let next = Calendar.current.date(byAdding: .day, value: interval, to: Date()) ?? Date()
        return next.formatted(.relative(presentation: .named))
    }

    private var isMain: Bool { rating != .again && rating != .easy }

    var body: some View {
        Group {
            // 「会」是最常点的那个，用实色玻璃；另外两个用透明玻璃
            if isMain {
                Button(action: action) { label(pickle.paper) }
                    .buttonStyle(.glassProminent)
                    .tint(pickle.ink)
            } else {
                Button(action: action) { label(pickle.ink) }
                    .buttonStyle(.glass)
            }
        }
        .buttonBorderShape(.roundedRectangle(radius: 24))
        .accessibilityLabel("\(rating.title)，\(hint)")
    }

    private func label(_ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(rating.title).font(.headline)
            Text(hint).font(.footnote)
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, minHeight: 50)
    }
}
