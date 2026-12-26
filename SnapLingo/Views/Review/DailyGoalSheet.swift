//
//  DailyGoalSheet.swift
//  SnapLingo
//
//  每天学几个新词：在复习页点铅笔，或者在「我的」里点「每天学新词」打开。
//  选几个，袋子里就伸出几张纸条。复习量由算法排（到期的全部复习），这里不让用户定。
//

import SwiftUI
import SwiftData

struct DailyGoalSheet: View {
    @Bindable var settings: UserSettings

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pickle) private var pickle
    @Namespace private var marker
    /// 按内容高度定面板高度：字调大了也不会被截断
    @State private var contentHeight: CGFloat = 540

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PickleTitle(text: String(localized: "goal.title", defaultValue: "每天学几个**新词**？", comment: "Title of the daily goal sheet, e.g. 'How many **new words** a day?'. The part inside ** ** is italic"), style: .serif, size: 31, lines: 2)
                .foregroundStyle(pickle.ink)
                .padding(.horizontal, 24)

            SlipFan(count: settings.newWordsPerDay)
                .padding(.horizontal, 24)
                .padding(.top, 2)

            HStack(spacing: 0) {
                ForEach(StudyPace.dailyOptions, id: \.self) { count in
                    option(count)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .sensoryFeedback(.selection, trigger: settings.newWordsPerDay)

            VStack(spacing: 2) {
                Text("约 \(StudyPace.minutes(forNewWords: settings.newWordsPerDay)) 分钟", comment: "Under a daily new-word goal option: about N minutes a day")
                    .contentTransition(.numericText())
                Text("到期的复习会先排，不算在里面")
                    .font(.footnote)
            }
            .font(.callout)
            .foregroundStyle(pickle.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 12)

            PickleBottomButton(title: String(localized: "完成"), symbol: "checkmark") { dismiss() }
                .padding(.top, 22)
        }
        .padding(.top, 30)
        .padding(.bottom, 8)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(pickle.paper.ignoresSafeArea())
        .presentationDetents([.height(contentHeight)])
        .presentationDragIndicator(.visible)
    }

    private func option(_ count: Int) -> some View {
        let selected = settings.newWordsPerDay == count
        return Button {
            pick(count)
        } label: {
            Text(verbatim: "\(count)")
                .font(.custom(PickleFont.serif, fixedSize: 34))
                .foregroundStyle(selected ? pickle.onAccent : pickle.muted)
                .marked(selected, color: pickle.accent, in: marker)
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(count) 个")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func pick(_ count: Int) {
        withAnimation(.snappy(duration: 0.28)) { settings.newWordsPerDay = count }
        settings.paceCheckDone = true
        try? context.save()
        StudyReminder.refresh(context: context)
    }
}
