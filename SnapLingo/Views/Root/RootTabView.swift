//
//  RootTabView.swift
//  SnapLingo
//

import CoreSpotlight
import SwiftUI
import SwiftData

struct RootTabView: View {
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.pickle) private var pickle
    @State private var sampleToReview: StudyScope?
    @AppStorage(HomeTheme.storageKey) private var themeRaw = HomeTheme.standard.rawValue
    @Query private var words: [VocabWord]
    @Query(sort: \ReviewLog.reviewedAt) private var logs: [ReviewLog]
    @Query(sort: \UserSettings.createdAt) private var settingsRows: [UserSettings]

    /// 今天还有没有要学的词（图片底部导航里“复习”图标上的小圆点；系统标签栏不显示角标，
    /// 红色数字太抢眼，复习页顶部已经写了今天的数量）
    private var todayPlan: DailyPlan {
        guard let settings = settingsRows.first else { return .empty }
        return StudyStore.plan(settings: settings, words: words, logs: logs)
    }

    var body: some View {
        @Bindable var coordinator = coordinator

        // iOS 26 的系统玻璃标签栏；拍照放在标签栏上方的附属按钮里。
        // 想换回图片做的底部导航：把 AppTabBar.usesSystemTabBar 改成 false
        TabView(selection: Binding(
            get: { coordinator.selectedTab },
            set: { tab in
                // 快门只是一个按钮：打开相机，标签停在原来那页
                if tab == .snap { coordinator.startScan() } else { coordinator.selectedTab = tab }
            }
        )) {
            Tab("记录", systemImage: "photo.on.rectangle.angled", value: AppTab.home) {
                HomeView().hidingSystemTabBar()
                    .tint(pickle.line)
            }
            Tab("复习", systemImage: "rectangle.on.rectangle.angled", value: AppTab.review) {
                ReviewView().hidingSystemTabBar()
                    .tint(pickle.line)
            }
            if AppTabBar.usesSystemTabBar {
                // role: .search 让系统把它放成标签栏右边独立的圆形玻璃按钮
                Tab("拍照", systemImage: "camera.fill", value: AppTab.snap, role: .search) {
                    Color.clear
                }
                .accessibilityLabel("拍一拍，扫描新场景")
            }
        }
        // 选中的标签用墨色（页面内容在上面单独设回品牌色）
        .tint(AppTabBar.usesSystemTabBar ? pickle.ink : pickle.line)
        .modifier(SystemTabBarChrome())
        .fullScreenCover(isPresented: $coordinator.showingScan) {
            ScanFlowView()
        }
        .fullScreenCover(item: $coordinator.sampleScene, onDismiss: {
            guard let scope = sampleToReview else { return }
            sampleToReview = nil
            coordinator.startStudy(scope)
        }) { sample in
            NavigationStack {
                WordPickerView(sample: sample, language: settingsRows.first?.nativeLanguage ?? NativeLanguage()) { scope in
                    sampleToReview = scope
                    coordinator.sampleScene = nil
                }
            }
        }
        .fullScreenCover(item: $coordinator.studyRequest) { request in
            StudySessionView(request: request)
        }
        .onChange(of: todayPlan, initial: true) { _, plan in
            coordinator.reviewPending = plan.hasWork
            WidgetBridge.update(plan: plan, words: words)
            // 也覆盖当天新增词、改目标、撤销评分及手表同步引起的计划变化。
            if plan.doneToday > 0, let latest = logs.last, Calendar.current.isDateInToday(latest.reviewedAt),
               latest.dayProgress != plan.overallProgress {
                latest.dayProgress = plan.overallProgress
            }
        }
        #if DEBUG
        .task { openDebugScreen() }
        #endif
        .onChange(of: themeRaw) { WidgetBridge.update(plan: todayPlan, words: words) }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            guard let id = SpotlightIndexer.wordID(from: activity) else { return }
            coordinator.showingScan = false
            coordinator.sampleScene = nil
            sampleToReview = nil
            coordinator.studyRequest = nil
            coordinator.selectedTab = .review
            coordinator.openWordID = id
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active, !SnapLingoApp.isDemoPreview else { return }
            // 先收下小组件上评的分，再把新的计划写回去
            WidgetBridge.importRatings(context: context)
            SpotlightIndexer.reindex(words)
            let settings = UserSettings.current(in: context)
            SpeechService.shared.accent = settings.accent
            ExplanationQueue.shared.run(context: context)
            StudyReminder.refresh(context: context)
        }
    }

    #if DEBUG
    /// 截图用：-screen review / camera / study 直接打开对应页面（我的页在 HomeView 里处理）
    private func openDebugScreen() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-screen"), index + 1 < arguments.count else { return }
        switch arguments[index + 1] {
        case "review", "library", "month", "goal", "photo", "folder", "mistakes", "daysheet": coordinator.selectedTab = .review
        case "camera": coordinator.startScan()
        case "study": coordinator.startStudy()
        // 新词先看问题；answer 直接翻到意思那一面
        case "question", "answer": coordinator.startStudy(.day(Date()))
        case "recall": coordinator.startStudy(.today(extraNew: 0))
        case "word":
            // -screen word -openWord dozen：直接打开单词详情（录视频用）
            let wanted = arguments.firstIndex(of: "-openWord").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "sourdough"
            if let word = words.first(where: { $0.word == wanted }) {
                coordinator.selectedTab = .review
                coordinator.openWordID = word.id
            }
        default: break
        }
    }
    #endif
}
