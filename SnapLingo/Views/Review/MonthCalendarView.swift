//
//  MonthCalendarView.swift
//  SnapLingo
//
//  整月日历：和复习页那一周用同一支笔。那天的计划完成多少，圈就画多少；下面的小点 = 那天捡了词。
//  点一天，弹出「这一天」。
//

import SwiftUI
import SwiftData

struct MonthCalendarView: View {
    @State var month: Date
    var onPick: (Date) -> Void

    @Environment(\.pickle) private var pickle
    @Query private var records: [LearningRecord]
    @Query(sort: \Scan.createdAt) private var allScans: [Scan]
    private var scans: [Scan] { allScans.filter { !$0.isSamplePhoto } }
    @Query private var words: [VocabWord]
    @Query(sort: \ReviewLog.reviewedAt) private var logs: [ReviewLog]
    @Query(sort: \UserSettings.createdAt) private var settingsRows: [UserSettings]

    private let calendar = Calendar.current

    private var captures: [CaptureRecord] {
        scans.map { CaptureRecord(date: $0.createdAt, wordIDs: Set($0.words.map(\.id))) }
            + records.map { CaptureRecord(date: $0.createdAt, wordIDs: Set($0.words.map(\.id))) }
    }

    private func reviewDays(_ captures: [CaptureRecord]) -> [ReviewDay] {
        let plan = settingsRows.first.map { StudyStore.plan(settings: $0, words: words, logs: logs) } ?? .empty
        return ReviewDays.month(
            containing: month,
            progress: ReviewDays.progressByDay(logs: logs, todayPlan: plan),
            captures: captures,
            reviewDates: logs.map(\.reviewedAt)
        )
    }

    private var isCurrentMonth: Bool {
        calendar.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    var body: some View {
        let captures = captures
        let days = reviewDays(captures)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PickleTitle(text: "**\(monthName)**", style: .serif)
                    .foregroundStyle(pickle.ink)
                    .contentTransition(.opacity)
                    .padding(.horizontal, 24)
                grid(days)
                    .padding(.horizontal, 14)
                    .padding(.top, 24)
                summary(days, captures: captures)
                    .padding(.horizontal, 24)
                    .padding(.top, 34)
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
            .padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .background(pickle.paper.ignoresSafeArea())
        .navigationTitle(Text(verbatim: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("上个月", systemImage: "chevron.left") { shift(-1) }
                Button("下个月", systemImage: "chevron.right") { shift(1) }
                    .disabled(isCurrentMonth)
            }
        }
        .tint(pickle.ink)
        .sensoryFeedback(.selection, trigger: month)
    }

    /// 今年只写月份，别的年份带上年
    private var monthName: String {
        calendar.isDate(month, equalTo: Date(), toGranularity: .year)
            ? month.formatted(.dateTime.month(.wide))
            : month.formatted(.dateTime.year().month(.wide))
    }

    private func shift(_ value: Int) {
        guard let next = calendar.date(byAdding: .month, value: value, to: month) else { return }
        withAnimation(.snappy) { month = next }
    }

    // MARK: - 月历

    private func grid(_ days: [ReviewDay]) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        // 星期名跟随语言（日 一 二… / S M T…），从这个地区的一周第一天开始排
        let weekdays = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        let symbols = Array(weekdays[first...] + weekdays[..<first])
        let blanks = ReviewDays.leadingBlanks(forMonthContaining: month, calendar: calendar)
        return VStack(spacing: 14) {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.footnote)
                        .foregroundStyle(pickle.muted)
                }
            }
            .accessibilityHidden(true)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(0..<blanks, id: \.self) { _ in Color.clear.frame(height: 40) }
                ForEach(days) { day in
                    ReviewDayMark(day: day, showsWeekday: false) { onPick(day.date) }
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    // MARK: - 这个月

    /// 「**17 天**学过或捡过 / 袋子里多了 **38 个词**」
    @ViewBuilder
    private func summary(_ days: [ReviewDay], captures: [CaptureRecord]) -> some View {
        let active = days.count(where: \.canOpen)
        let picked = Set(captures.filter { calendar.isDate($0.date, equalTo: month, toGranularity: .month) }.flatMap(\.wordIDs)).count
        VStack(alignment: .leading, spacing: 0) {
            if active == 0 {
                PickleTitle(text: String(localized: "month.empty", defaultValue: "这个月**还没有记录**", comment: "Month page when nothing was picked up or studied. The part inside ** ** is italic"), style: .serif, size: 27)
            } else {
                PickleTitle(text: active == 1
                    ? String(localized: "month.day", defaultValue: "这个月用了**一天**", comment: "Month page: the user was active on exactly one day")
                    : String(localized: "month.days", defaultValue: "这个月用了 **\(active) 天**", comment: "Month page: number of days the user picked up or studied words, like '**17 days** this month'"), style: .serif, size: 27)
                PickleTitle(text: picked == 1
                    ? String(localized: "month.word", defaultValue: "袋子里多了**一个词**", comment: "Month page: exactly one new word this month")
                    : String(localized: "month.words", defaultValue: "袋子里多了 **\(picked) 个词**", comment: "Month page: new words this month, like '**38 words** in the bag'"), style: .serif, size: 27)
                Text("点一天，复习那天的词")
                    .font(.callout)
                    .foregroundStyle(pickle.muted)
                    .padding(.top, 10)
            }
        }
        .foregroundStyle(pickle.ink)
    }
}
