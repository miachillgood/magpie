//
//  SessionCompleteView.swift
//  SnapLingo
//

import SwiftUI
import SwiftData

/// 本轮按首次答对、重练答对、还需练习分组；另列今日计划的去重计数。
struct SessionCompleteView: View {
    let session: StudySession
    /// 今天还有要学的词：再开一轮今日计划
    var onContinue: () -> Void
    /// 今天的计划学完了、还有新词在排队：多学 5 个
    var onMore: () -> Void
    var onDone: () -> Void

    @Query private var words: [VocabWord]
    @Query(sort: \ReviewLog.reviewedAt) private var logs: [ReviewLog]
    @Query(sort: \UserSettings.createdAt) private var settingsRows: [UserSettings]
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebrate = 0
    @State private var appeared = false
    /// 纸条收进袋子了
    @State private var tucked = false
    @Environment(\.pickle) private var pickle
    /// 这一屏里刚回答过「节奏合适吗？」，显示调整后的结果
    @State private var paceAnswered = false

    private var plan: DailyPlan {
        guard let settings = settingsRows.first else { return .empty }
        return StudyStore.plan(settings: settings, words: words, logs: logs)
    }

    private var backlog: Int { words.filter { $0.state == .new && !$0.excludedFromReview }.count }

    /// 第一次有新词因为每日上限在排队时，问一次节奏（只在今日计划里问）
    private var showsPaceCheck: Bool {
        guard let settings = settingsRows.first, case .today = session.scope else { return false }
        return paceAnswered || StudyPace.shouldAsk(plan: plan, backlog: backlog, asked: settings.paceCheckDone)
    }

    /// 主按钮：还有要学的就继续，计划学完了还有新词就多学几个，都没有就不放
    private var primary: (title: String, action: () -> Void)? {
        if plan.hasWork { return (String(localized: "继续复习"), onContinue) }
        if backlog > 0 { return (String(localized: "再学 5 个新词"), onMore) }
        return nil
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                result.frame(minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .pickleBottomBar(over: pickle.paper) { buttons }
    }

    /// 这一轮练过的词，写在纸条上收进袋子
    private var slipWords: [String] {
        Array(session.practisedWords.map(\.word).filter { $0.count <= 11 }.prefix(3))
    }

    private var title: String {
        guard session.completedCount > 0 else {
            return String(localized: "review.title.none", defaultValue: "今天**不用复习**", comment: "Review tab title when nothing is due today. The part inside ** ** is italic")
        }
        return session.completedCount == 1
            ? String(localized: "complete.title.one", defaultValue: "**一个词**，收好了", comment: "Title of the page after a study round of exactly one word. The part inside ** ** is italic")
            : String(localized: "complete.title.many", defaultValue: "**\(session.completedCount) 个词**，收好了", comment: "Title of the page after a study round, like \"8 words, in the bag.\". The part inside ** ** is italic")
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 0) {
            PickleTitle(text: title, style: .serif)
                .foregroundStyle(pickle.ink)
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .modifier(Entrance(appeared: appeared, delay: 0, reduceMotion: reduceMotion))

            // 先看见纸条，再一张张收进袋子
            SlipsBag(words: slipWords, tucked: tucked)
                .padding(.top, 14)

            VStack(alignment: .leading, spacing: 0) {
                if session.completedCount > 0 {
                    HStack(alignment: .top, spacing: 12) {
                        count(session.rememberedCount, label: "首次答对")
                        count(session.recoveredIDs.count, label: "重练答对")
                        count(session.needsPracticeCount, label: "还需练习", marked: session.needsPracticeCount > 0)
                    }
                    .padding(.top, 14)
                    .modifier(Entrance(appeared: appeared, delay: 0.3, reduceMotion: reduceMotion))
                }

                Text("今日累计 · 新学 \(plan.newDone) · 复习 \(plan.reviewsDone)")
                    .font(.subheadline)
                    .foregroundStyle(pickle.muted)
                    .padding(.top, 22)

                if let undo = session.pendingUndo {
                    Button {
                        withAnimation(.smooth) { session.undoLast(context: context) }
                    } label: {
                        HStack(spacing: 6) {
                            Label("撤销上次评分", systemImage: "arrow.uturn.backward")
                            Text(verbatim: undo.word.word).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(pickle.ink)
                    .frame(minHeight: 44)
                }

                if showsPaceCheck, let settings = settingsRows.first {
                    PaceCheckCard(settings: settings, newDone: plan.newDone, backlog: backlog, answered: paceAnswered) { step in
                        answerPace(settings: settings, step: step)
                    }
                    .padding(.top, 18)
                    .modifier(Entrance(appeared: appeared, delay: 0.45, reduceMotion: reduceMotion))
                }
            }
            .padding(.horizontal, 24)

            Spacer(minLength: Spacing.md)
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.success, trigger: celebrate)
        .task {
            guard !appeared else { return }
            appeared = true
            guard session.completedCount > 0 else { return }
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(900)) }
            tucked = true
            celebrate += 1
        }
    }

    private var buttons: some View {
        VStack(spacing: 2) {
            if let primary {
                PickleBottomButton(title: primary.title, action: primary.action)
                Button("回到首页", action: onDone)
                    .buttonStyle(.plain)
                    .font(.headline)
                    .foregroundStyle(pickle.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            } else {
                PickleBottomButton(title: String(localized: "回到首页"), symbol: nil, action: onDone)
            }
        }
    }

    private func answerPace(settings: UserSettings, step: Int) {
        withAnimation(.snappy) {
            settings.newWordsPerDay = StudyPace.adjusted(settings.newWordsPerDay, by: step)
            settings.paceCheckDone = true
            paceAnswered = true
        }
        try? context.save()
        StudyReminder.refresh(context: context)
    }

    /// 一个大数字，下面写它是什么；要再练的那一个用马克笔标出来
    private func count(_ value: Int, label: LocalizedStringKey, marked: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value, format: .number)
                .font(.custom(PickleFont.serif, fixedSize: 44))
                .foregroundStyle(marked ? pickle.onAccent : pickle.ink)
                .contentTransition(.numericText())
                .marked(marked, color: pickle.accent)
                .padding(.leading, marked ? 9 : 0)
            Text(label)
                .font(.footnote)
                .foregroundStyle(pickle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// 「节奏合适吗？」：少一点 / 刚好 / 多一点，往下或往上挪一档；答完换成一句结果
private struct PaceCheckCard: View {
    let settings: UserSettings
    var newDone: Int
    var backlog: Int
    var answered: Bool
    var onAnswer: (Int) -> Void

    var body: some View {
        VStack(spacing: Spacing.sm) {
            if answered {
                Text("以后每天 \(settings.newWordsPerDay) 个新词，可以在复习页上改")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.homeMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 4) {
                    Text("节奏合适吗？")
                        .font(.headline.weight(.heavy))
                    Text("今天的 \(newDone) 个新词学完了，还有 \(backlog) 个在排队。")
                        .font(.subheadline)
                        .foregroundStyle(Theme.homeMuted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Spacing.xs) {
                    choice("少一点", step: -1)
                    choice("刚好", step: 0)
                    choice("多一点", step: 1)
                }
            }
        }
        .foregroundStyle(Theme.homeInk)
        .frame(maxWidth: .infinity)
        .padding(Spacing.md)
        .background(Theme.sheet, in: .rect(cornerRadius: 22, style: .continuous))
    }

    private func choice(_ title: LocalizedStringKey, step: Int) -> some View {
        Button { onAnswer(step) } label: {
            Text(title)
                .font(.subheadline.weight(.heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(step == 0 ? Theme.homeInk : Theme.insetFill, in: .capsule)
                .foregroundStyle(step == 0 ? Theme.cream : Theme.homeInk)
        }
        .buttonStyle(.pressable)
    }
}
