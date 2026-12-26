//
//  ReviewHero.swift
//  SnapLingo
//
//  复习页最上面：今天有几个词、袋子里掉出来的几张纸条、开始按钮。
//  新词和复习各几个写在一行里，点铅笔可以改每天几个新词（DailyGoalSheet）。
//

import SwiftUI

struct ReviewHero: View {
    var plan: DailyPlan
    /// 今天要学的几个词，写在纸条上
    var words: [String]
    /// 之后几天的复习量（只用前两个有复习的日子）
    var upcoming: [ForecastDay]
    /// 还没排进计划的新词
    var backlog: Int
    var isLibraryEmpty = false
    var onStart: () -> Void
    var onMore: () -> Void
    var onEditGoal: () -> Void
    var onScan: () -> Void = {}
    var onSample: () -> Void = {}

    @Environment(\.pickle) private var pickle
    @State private var out = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PickleTitle(text: title, style: .serif)
                .foregroundStyle(pickle.ink)
                .contentTransition(.numericText())
                .padding(.horizontal, 24)

            SlipsBag(words: words, out: out)
                .padding(.top, 10)

            VStack(alignment: .leading, spacing: 0) {
                if isLibraryEmpty {
                    emptyLibrary
                } else {
                    summary
                    actions
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
        }
        .onAppear { out = true }
    }

    // MARK: - 标题

    private var title: String {
        if isLibraryEmpty {
            return String(localized: "review.title.empty", defaultValue: "先从**一张照片**开始", comment: "Review tab title before any word is saved. The part inside ** ** is italic")
        }
        if plan.hasWork {
            return plan.remaining == 1
                ? String(localized: "review.title.one", defaultValue: "今天有**一个词**", comment: "Review tab title when exactly one word is due today. The part inside ** ** is italic")
                : String(localized: "review.title.many", defaultValue: "今天有**\(plan.remaining) 个词**", comment: "Review tab title: how many words are due today, like \"8 words for today.\". The part inside ** ** is italic")
        }
        return plan.doneToday > 0
            ? String(localized: "review.title.done", defaultValue: "今天**学完了**", comment: "Title when today's words are all studied. The part inside ** ** is italic")
            : String(localized: "review.title.none", defaultValue: "今天**不用复习**", comment: "Review tab title when nothing is due today. The part inside ** ** is italic")
    }

    // MARK: - 一行说明

    private var summary: some View {
        Button(action: onEditGoal) {
            HStack(spacing: 7) {
                Text(summaryText)
                    .multilineTextAlignment(.leading)
                Image(systemName: "pencil")
                    .font(.system(size: 13, weight: .semibold))
            }
            .font(.callout)
            .foregroundStyle(pickle.muted)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("调整每天学几个新词"))
    }

    private var summaryText: String {
        if plan.hasWork {
            let new = max(plan.newTarget - plan.newDone, 0), review = max(plan.reviewTarget - plan.reviewsDone, 0)
            return [
                new > 0 ? String(localized: "review.summary.new", defaultValue: "\(new) 个新词", comment: "Review tab, one line under the drawing: number of new words left today") : nil,
                review > 0 ? String(localized: "review.summary.due", defaultValue: "\(review) 个要复习", comment: "Review tab, one line under the drawing: number of words to go over again today") : nil
            ].compactMap { $0 }.joined(separator: " · ")
        }
        return upcomingText.map { String(localized: "下一次：\($0)", comment: "Next reviews, e.g. 'Next: Tomorrow 5 · Thursday 3'") }
            ?? String(localized: "拍一个新场景，积累更多单词")
    }

    /// “明天 5 个 · 周四 3 个”
    private var upcomingText: String? {
        let parts = upcoming.prefix(2).map { day in
            let name = HomeDates.upcomingName(for: day.date)
            return String(localized: "\(name) \(day.count) 个", comment: "Upcoming reviews on a day, e.g. 'Tomorrow: 5'")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - 按钮

    @ViewBuilder
    private var actions: some View {
        if plan.hasWork {
            HStack(spacing: 16) {
                PicklePillButton(title: String(localized: "开始复习"), symbol: nil, action: onStart)
                Spacer(minLength: 0)
                Text("review.minutes \(max(1, Int((Double(plan.remaining) * 0.7).rounded(.up))))", comment: "Next to the start button: about how many minutes today's review takes")
                    .font(.subheadline)
                    .foregroundStyle(pickle.muted)
            }
            .padding(.top, 4)
        } else if backlog > 0 {
            PicklePillButton(title: String(localized: "再学 5 个新词"), symbol: "plus", action: onMore)
                .padding(.top, 4)
        }
    }

    private var emptyLibrary: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("从面包店的照片里挑几个词，保存后就能开始复习。")
                .font(.callout)
                .foregroundStyle(pickle.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 18) {
                PicklePillButton(title: String(localized: "试试第一次复习"), symbol: nil, action: onSample)
                Button(action: onScan) {
                    Label("去拍一个", systemImage: "camera")
                        .font(.headline)
                        .foregroundStyle(pickle.ink)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 最近一周

/// 七天排一行。那天的目标完成多少，圈就画多少，完成了就是一整圈（和圈单词同一支笔）。
/// 日期下面的小点 = 那天捡了词。
struct ReviewWeekRow: View {
    var days: [ReviewDay]
    var onPick: (Date) -> Void
    var onMonth: () -> Void

    @Environment(\.pickle) private var pickle

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button(action: onMonth) {
                PickleRowTitle(text: String(localized: "这**周**", comment: "Section title: this week. The part inside ** ** is italic"))
            }
            .buttonStyle(.plain)
            .accessibilityHint("查看整月")

            HStack(spacing: 0) {
                ForEach(days) { day in
                    ReviewDayMark(day: day) { onPick(day.date) }
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, -8)
        }
    }
}

/// 一天：数字、用笔画的进度圈、捡过词的小点。复习页的一周和整月日历共用
struct ReviewDayMark: View {
    var day: ReviewDay
    /// 上面要不要写星期几（整月日历里写在最上面一行）
    var showsWeekday = true
    var action: () -> Void

    @Environment(\.pickle) private var pickle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var isToday: Bool { Calendar.current.isDateInToday(day.date) }
    /// 旧版没有保存目标的日子，练过就画半圈
    private var progress: Double { day.planProgress ?? (day.reviewed ? 0.5 : 0) }

    var body: some View {
        Button(action: action) {
            VStack(spacing: showsWeekday ? 7 : 3) {
                if showsWeekday {
                    Text(HomeDates.narrowWeekday(for: day.date))
                        .font(.footnote)
                        .foregroundStyle(pickle.muted)
                }
                Text("\(Calendar.current.component(.day, from: day.date))")
                    .font(.system(size: 17, weight: isToday ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? pickle.onAccent : day.canOpen ? pickle.ink : pickle.muted.opacity(0.7))
                    .frame(width: 40, height: 40)
                    .background {
                        if isToday {
                            PickleDrawing(name: "PickleBlob")
                                .foregroundStyle(pickle.accent)
                                .frame(width: 32, height: 32)
                        }
                    }
                    .overlay {
                        RingShape()
                            .trim(from: 0, to: shown || reduceMotion ? min(progress, 1) : 0)
                            .stroke(pickle.line, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                            .padding(1)
                            .animation(.easeOut(duration: 0.8).delay(0.2), value: shown)
                    }
                Circle()
                    .fill(day.hasCaptures ? pickle.line : .clear)
                    .frame(width: 5, height: 5)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!day.canOpen)
        .onAppear { shown = true }
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var parts = [isToday ? String(localized: "今天") : HomeDates.dateText(for: day.date)]
        if day.hasCaptures { parts.append(String(localized: "\(day.scanCount) 条记录，\(day.wordCount) 个词")) }
        if day.reviewed {
            parts.append(String(localized: "练习了 \(day.reviewCount) 次"))
            if (day.planProgress ?? 0) >= 1 { parts.append(String(localized: "完成目标", comment: "Accessibility: reached the daily review goal")) }
        } else {
            parts.append(String(localized: "没有练习"))
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - 一行标题 + 箭头

/// 「这周 →」这样的一行：左边是衬线标题，右边一个箭头，整行都能点
struct PickleRowTitle: View {
    var text: String
    var note: String?
    var arrow = true
    @Environment(\.pickle) private var pickle

    var body: some View {
        HStack(spacing: 10) {
            PickleTitle(text: text, style: .serif, size: 29)
                .foregroundStyle(pickle.ink)
            Spacer(minLength: 8)
            if let note {
                Text(verbatim: note)
                    .font(.subheadline)
                    .foregroundStyle(pickle.muted)
            }
            if arrow {
                Image(systemName: "arrow.right")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(pickle.line)
            }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

// MARK: - 老是记不住的

/// 几个词直接写出来，第一个用马克笔标出来；点标题看全部，点按钮只练这几个
struct TrickyWords: View {
    var words: [VocabWord]
    var onStudy: () -> Void

    @Environment(\.pickle) private var pickle

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: ReviewRoute.mistakes) {
                PickleRowTitle(
                    text: String(localized: "review.tricky", defaultValue: "老是**记不住的**", comment: "Section title on the Review tab: words the user keeps getting wrong. The part inside ** ** is italic")
                )
            }
            .buttonStyle(.plain)

            FlowLayout(spacing: 22) {
                ForEach(Array(words.prefix(5).enumerated()), id: \.element.id) { index, word in
                    NavigationLink(value: word) {
                        Text(verbatim: word.word)
                            .font(.title3.weight(.medium))
                            .foregroundStyle(index == 0 ? pickle.onAccent : pickle.ink)
                            .marked(index == 0, color: pickle.accent)
                            .frame(minHeight: 40)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)

            PicklePillButton(title: String(localized: "开始重练"), symbol: nil, action: onStudy)
                .padding(.top, 2)
        }
    }
}
