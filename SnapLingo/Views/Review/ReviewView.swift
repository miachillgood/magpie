//
//  ReviewView.swift
//  SnapLingo
//
//  「复习」标签页（词库也合并在这里）：
//  今日复习是主角，场景是特色，日期是一条轻量的线索，熟悉程度只在词库里当筛选。
//

import SwiftUI
import SwiftData

struct ReviewView: View {
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.pickle) private var pickle
    @Query private var records: [LearningRecord]
    @Query(sort: \Scan.createdAt, order: .reverse) private var allScans: [Scan]
    private var scans: [Scan] { allScans.filter { !$0.isSamplePhoto } }
    @Query private var words: [VocabWord]
    @Query(sort: \ReviewLog.reviewedAt) private var logs: [ReviewLog]
    @Query(sort: \UserSettings.createdAt) private var settingsRows: [UserSettings]
    @Query(sort: \WordFolder.lastUsedAt, order: .reverse) private var folders: [WordFolder]
    @State private var path = NavigationPath()
    @State private var creatingFolder = false
    @State private var pickedDay: PickedDay?
    @State private var editingGoal = false
    @Namespace private var zoom

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 36)
            }
            .scrollIndicators(.hidden)
            .scrollEdgeEffectStyle(.hard, for: .top)
            .background(pickle.paper.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { PickleWordmark() }
                    .sharedBackgroundVisibility(.hidden)
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("搜索词库", systemImage: "magnifyingglass") {
                        path.append(ReviewRoute.library(.all, searching: true))
                    }
                    .tint(pickle.ink)
                    // 不常用的几件事收进「更多」
                    Menu {
                        Button("批量导入", systemImage: "square.and.arrow.down") { path.append(ReviewRoute.importPack) }
                        Button("我的词集", systemImage: "books.vertical") { path.append(ReviewRoute.packs) }
                        Button("新建文件夹", systemImage: "folder.badge.plus") { creatingFolder = true }
                        Divider()
                        Button("每天学几个新词", systemImage: "slider.horizontal.3") { editingGoal = true }
                    } label: {
                        Label("更多", systemImage: "ellipsis")
                    }
                    .tint(pickle.ink)
                }
            }
            .appTabBar()
            .navigationDestination(for: ReviewRoute.self) { route in
                switch route {
                case .library(let filter, let searching):
                    // 用系统的普通推入：放大过渡和大标题 + 搜索框一起用时，动画里排版是错的，结束时会跳一下
                    WordsView(initialFilter: filter, startsSearching: searching)
                case .month(let month):
                    MonthCalendarView(month: month) { pickedDay = PickedDay(date: $0) }
                case .mistakes:
                    MistakesView()
                case .collection(let source):
                    CollectionWordsView(source: source)
                case .importPack:
                    PackImportView()
                case .packs:
                    LearningToolsView()
                }
            }
            .sheet(isPresented: $editingGoal) {
                if let settings = settingsRows.first {
                    DailyGoalSheet(settings: settings)
                }
            }
            .sheet(isPresented: $creatingFolder) {
                FolderEditorView { folder in
                    path.append(ReviewRoute.collection(.folder(folder)))
                }
            }
            .libraryDestinations(zoom: zoom)
            #if DEBUG
            .task { await openDebugPage() }
            #endif
            .onChange(of: coordinator.openWordID, initial: true) { _, id in
                guard let id, let word = words.first(where: { $0.id == id }) else { return }
                coordinator.openWordID = nil
                path = NavigationPath()
                path.append(word)
            }
            .sheet(item: $pickedDay) { picked in
                DayReviewSheet(
                    day: picked.date,
                    onStudy: { studyDay(picked.date) },
                    onOpenScan: { scan in
                        pickedDay = nil
                        path.append(scan)
                    },
                    onOpenWord: { word in
                        pickedDay = nil
                        path.append(word)
                    }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        // 工具栏上的按钮都用墨色
        .tint(pickle.ink)
    }

    #if DEBUG
    /// 截图用：-screen library / month / goal / photo / folder
    private func openDebugPage() async {
        let arguments = ProcessInfo.processInfo.arguments
        guard path.isEmpty, let index = arguments.firstIndex(of: "-screen"), index + 1 < arguments.count else { return }
        try? await Task.sleep(for: .milliseconds(600))
        switch arguments[index + 1] {
        case "library": path.append(ReviewRoute.library(.all))
        case "month": path.append(ReviewRoute.month(Date()))
        case "goal": editingGoal = true
        case "photo": if let scan = scans.max(by: { $0.tokens.count < $1.tokens.count }) { path.append(scan) }
        case "mistakes": path.append(ReviewRoute.mistakes)
        case "daysheet": pickedDay = PickedDay(date: Date())
        case "folder": if let first = categoryCounts.first { path.append(ReviewRoute.collection(.category(first.scene))) }
        default: break
        }
    }
    #endif

    // MARK: - 数据

    private var today: Date { Calendar.current.startOfDay(for: Date()) }

    private var plan: DailyPlan {
        guard let settings = settingsRows.first else { return .empty }
        return StudyStore.plan(settings: settings, words: words, logs: logs)
    }

    /// 写在纸条上的几个词：先放要复习的，再放新词，太长的不放
    private func slipWords(for plan: DailyPlan) -> [String] {
        let byID = Dictionary(words.map { ($0.id, $0.word) }, uniquingKeysWith: { first, _ in first })
        return Array((plan.reviewIDs + plan.newIDs).compactMap { byID[$0] }.filter { $0.count <= 11 }.prefix(3))
    }

    /// 明天以后最近的两个有复习的日子
    private var upcoming: [ForecastDay] {
        Array(DailyPlanner.forecast(words: words, days: 14).dropFirst().filter { $0.count > 0 }.prefix(2))
    }

    private var backlog: Int {
        words.filter { $0.state == .new && !$0.excludedFromReview }.count
    }

    private func recentDays(plan: DailyPlan) -> [ReviewDay] {
        ReviewDays.recent(
            count: 7,
            progress: ReviewDays.progressByDay(logs: logs, todayPlan: plan),
            captures: scans.map { CaptureRecord(date: $0.createdAt, wordIDs: Set($0.words.map(\.id))) }
                + records.map { CaptureRecord(date: $0.createdAt, wordIDs: Set($0.words.map(\.id))) },
            reviewDates: logs.map(\.reviewedAt)
        )
    }

    /// 有词的分类，按分类的固定顺序
    private var categoryCounts: [(scene: SceneType, count: Int)] {
        let counts = Dictionary(grouping: words, by: { SceneType.of($0) }).mapValues(\.count)
        return SceneType.allCases.compactMap { scene in counts[scene].map { (scene, $0) } }
    }

    /// 错词：最近一次点了「不会」、还没答对的词，最近错的在前
    private var mistakeWords: [VocabWord] {
        let ids = MeStats.mistakeWordIDs(words.map { MistakeRecord(id: $0.id, mistakeAt: $0.mistakeAt, excludedFromReview: $0.excludedFromReview) })
        let byID = Dictionary(words.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    private var learningProgress: LearningProgress {
        MeStats.progress(
            words: words.map { ProgressRecord(id: $0.id, state: $0.state, excludedFromReview: $0.excludedFromReview) },
            events: logs.map { IntervalEvent(wordID: $0.wordID, reviewedAt: $0.reviewedAt, intervalAfter: $0.intervalAfter) }
        )
    }

    // MARK: - 布局

    @ViewBuilder
    private var content: some View {
        let plan = plan
        ReviewHero(
            plan: plan,
            words: words.isEmpty ? ["?"] : slipWords(for: plan),
            upcoming: upcoming,
            backlog: backlog,
            isLibraryEmpty: words.isEmpty,
            onStart: { coordinator.startStudy() },
            onMore: { coordinator.startStudy(.today(extraNew: 5)) },
            onEditGoal: { editingGoal = true },
            onScan: { coordinator.startScan() },
            onSample: { coordinator.sampleScene = .bakery }
        )
        .padding(.top, 6)

        if !words.isEmpty {
            ReviewWeekRow(
                days: recentDays(plan: plan),
                onPick: { pickedDay = PickedDay(date: $0) },
                onMonth: { path.append(ReviewRoute.month(Date())) }
            )
            .padding(.horizontal, 24)
            .padding(.top, 40)

            let mistakes = mistakeWords
            if !mistakes.isEmpty {
                TrickyWords(words: mistakes) {
                    coordinator.startStudy(.words(mistakes.map(\.id)))
                }
                .padding(.horizontal, 24)
                .padding(.top, 40)
            }

            // 自己建的文件夹和自动分类放在同一个格子里，点进去都一样
            CollectionGrid(
                folders: folders,
                categories: categoryCounts,
                sidePadding: 24,
                onOpen: { path.append(ReviewRoute.collection($0)) },
                onNew: { creatingFolder = true }
            )
            .padding(.top, 40)

            AllWordsRow(progress: learningProgress)
                .padding(.horizontal, 24)
                .padding(.top, 34)
        }
    }

    // MARK: - 动作

    /// 先收起半屏页，再打开学习（两个弹出层不能同时出现）
    private func studyDay(_ day: Date) {
        pickedDay = nil
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            coordinator.startStudy(.day(day))
        }
    }
}
