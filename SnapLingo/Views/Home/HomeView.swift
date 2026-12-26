//
//  HomeView.swift
//  SnapLingo
//
//  首页分三块：最近一次捡到了什么（布袋）→ 怎么说 → 每天的记录。
//  标题跟着那天离现在多久变化（见 HomeMood）。
//

import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(AppCoordinator.self) private var coordinator
    @Query(sort: \Scan.createdAt, order: .reverse) private var allScans: [Scan]
    /// 自己的照片；一张都没有时，先放圈过词的示例照片（欢迎页里那张），首页不会空着
    private var scans: [Scan] {
        let own = allScans.filter { !$0.isSamplePhoto }
        return own.isEmpty ? allScans.filter { $0.isSamplePhoto && !$0.words.isEmpty } : own
    }
    @Query(sort: \LearningRecord.createdAt, order: .reverse) private var records: [LearningRecord]
    @Query private var words: [VocabWord]
    @Query(sort: \ReviewLog.reviewedAt) private var logs: [ReviewLog]
    @Query(sort: \UserSettings.createdAt) private var settingsRows: [UserSettings]
    @State private var path = NavigationPath()
    @State private var openedDebugPage = false
    @State private var scroll = ScrollPosition()
    @State private var showingMe = false
    @Environment(\.pickle) private var pickle
    @Namespace private var zoom

    var body: some View {
        let hero = hero
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 0) {
                    PickupHero(
                        title: title,
                        photos: hero.photos.filter { !$0.isVoice },
                        chips: hero.chips,
                        action: hero.action,
                        actionTitle: hero.actionTitle,
                        actionSymbol: hero.symbolLeads ? hero.actionSymbol : nil,
                        note: note(for: hero),
                        zoom: zoom,
                        onAction: perform,
                        onOpenBag: {
                            if let sample = hero.photos.first, sample.isSamplePhoto {
                                path.append(sample)
                            } else if let day = hero.photos.first?.createdAt {
                                path.append(HomeRoute.day(day))
                            } else {
                                coordinator.startScan()
                            }
                        }
                    )
                    .id(hero.mood)

                    NavigationLink(value: HomeRoute.sayIt) {
                        SayItDoor()
                            .matchedTransitionSource(id: Self.sayItID, in: zoom)
                    }
                    .buttonStyle(.pressable)
                    .padding(.horizontal, 24)
                    .padding(.top, 28)

                    DayTimeline(days: earlierDays(than: hero), showsWeekLink: !scans.isEmpty || !records.isEmpty, zoom: zoom)
                }
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollPosition($scroll)
            // 标题栏后面用实一点的边缘，滚过去的字不会和字标叠在一起
            .scrollEdgeEffectStyle(.hard, for: .top)
            .background(pickle.paper.ignoresSafeArea())
            .appTabBar()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { PickleWordmark() }
                    .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .topBarTrailing) {
                    // 系统的玻璃按钮
                    Button("我的", systemImage: "person") { showingMe = true }
                        .tint(pickle.ink)
                }
            }
            .libraryDestinations(zoom: zoom)
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .sayIt:
                    // 从那一块原地放大成整页，往下拖或从左边滑都能收回去
                    SayItView()
                        .navigationTransition(.zoom(sourceID: Self.sayItID, in: zoom))
                case .day(let day):
                    DayPageView(day: day, zoom: zoom)
                case .week:
                    WeekPageView(zoom: zoom)
                }
            }
            .onChange(of: coordinator.sayItRequest, initial: true) { _, request in
                guard request != nil else { return }
                coordinator.sayItRequest = nil
                showingMe = false
                path = NavigationPath([HomeRoute.sayIt])
            }
            .sheet(isPresented: $showingMe) {
                MeView()
            }
            #if DEBUG
            .task { openDebugPage() }
            #endif
        }
        // 工具栏上的按钮都用墨色
        .tint(pickle.ink)
    }

    private static let sayItID = "sayIt"

    #if DEBUG
    /// 截图用：-screen me / feed / day / week / say / sayresult 直接打开对应页面
    private func openDebugPage() {
        let arguments = ProcessInfo.processInfo.arguments
        guard !openedDebugPage, let index = arguments.firstIndex(of: "-screen"), index + 1 < arguments.count else { return }
        openedDebugPage = true
        switch arguments[index + 1] {
        case "me", "mebottom", "privacy", "leveltest", "levelresult": showingMe = true
        case "feed": scroll.scrollTo(y: 640)
        case "day": path.append(HomeRoute.day(latestDayScans.first?.createdAt ?? Date()))
        case "week": path.append(HomeRoute.week)
        case "say", "sayresult": path.append(HomeRoute.sayIt)
        default: break
        }
    }
    #endif

    // MARK: - 标题

    /// 今天我**捡到了** / 昨天我**捡到了** / 周六我**捡到了** / 上次我**捡到了**
    private var title: String {
        switch mood {
        case .today:
            String(localized: "今天我**捡到了**", comment: "Home title when photos were taken today. The part inside ** ** is handwritten, keep it short: Today I **picked up**")
        case .recent:
            String(localized: "\(HomeDates.whenPhrase(for: latestDayScans.first?.createdAt ?? Date()))我**捡到了**", comment: "Home title for the last day with photos. The argument is Yesterday or a weekday: Yesterday I **picked up**")
        case .away:
            String(localized: "上次我**捡到了**", comment: "Home title when the last photo is over a week old: Last time I **picked up**")
        case .empty:
            String(localized: "去捡**一个词**", comment: "Home title before the first photo: Pick up **a word**")
        }
    }

    /// 按钮右边：照片多就写几张，去了几个地方就写几个地点
    private func note(for hero: HomeHeroContent) -> String? {
        guard !hero.photos.isEmpty else { return String(localized: "或者试试示例", comment: "Small text next to the camera button on an empty home page; sample scenes are listed above it") }
        let places = PickleDay.places(of: hero.photos.filter { !$0.isVoice }).count
        if hero.photos.count > 3 { return String(localized: "\(hero.photos.count) 张照片") }
        return places > 1 ? String(localized: "\(places) 个地点") : String(localized: "\(hero.photos.count) 张照片")
    }

    /// 布袋里已经是最近那一天，下面从再前一天开始
    private func earlierDays(than hero: HomeHeroContent) -> [PickleDay] {
        let calendar = Calendar.current
        return PickleDay.all(scans: scans, records: records).compactMap { day in
            guard let shown = hero.photos.first?.createdAt, calendar.isDate(day.day, inSameDayAs: shown) else { return day }
            // 照片已经在布袋里了；那天要是还问过「怎么说」、查过词，这几条仍然列出来
            guard !day.voiceScans.isEmpty || !day.records.isEmpty else { return nil }
            return PickleDay(day: day.day, scans: day.voiceScans, records: day.records)
        }
    }

    // MARK: - 数据

    private var calendar: Calendar { .current }

    /// 最近一次拍照那天的全部照片（新的在前）
    private var latestDayScans: [Scan] {
        #if DEBUG
        // 截图用：-homePhotos 8 用已有照片凑满 N 张，看照片墙排版
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-homePhotos"),
           index + 1 < ProcessInfo.processInfo.arguments.count,
           let count = Int(ProcessInfo.processInfo.arguments[index + 1]), !scans.isEmpty {
            return (0..<count).map { scans[$0 % scans.count] }
        }
        #endif
        // 拍了但一个词都没存的照片不算，不然会出现「捡到 0 个词」
        return Self.latestDay(of: scans.filter { !$0.words.isEmpty }, calendar: calendar)
    }

    /// 最近一次拍照那天的所有照片（scans 按时间倒序）
    static func latestDay(of scans: [Scan], calendar: Calendar = .current) -> [Scan] {
        guard let latest = scans.first else { return [] }
        return scans.filter { calendar.isDate($0.createdAt, inSameDayAs: latest.createdAt) }
    }

    private var plan: DailyPlan {
        guard let settings = settingsRows.first else { return .empty }
        return StudyStore.plan(settings: settings, words: words, logs: logs)
    }

    private var mood: HomeMood {
        #if DEBUG
        if let forced = Self.forcedMood, forced == .empty || !scans.isEmpty { return forced }
        #endif
        return HomeMood.pick(latestScanDate: latestDayScans.first?.createdAt)
    }

    #if DEBUG
    /// 调试用：启动参数 -homeMood today / recent / away / empty 强制显示某种状态
    private static let forcedMood: HomeMood? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-homeMood"), index + 1 < arguments.count else { return nil }
        return HomeMood(rawValue: arguments[index + 1])
    }()
    #endif

    // MARK: - 顶部内容

    private var hero: HomeHeroContent {
        let day = latestDayScans
        guard !day.isEmpty, mood != .empty else { return emptyHero }
        switch mood {
        case .today: return todayHero(day)
        case .recent: return recentHero(day)
        default: return awayHero(day)
        }
    }

    /// 那天捡到的词（去重，先存的在前）
    private static func words(of day: [Scan]) -> [VocabWord] {
        var seen = Set<UUID>()
        return day.flatMap(\.words)
            .sorted { $0.addedAt < $1.addedAt }
            .filter { seen.insert($0.id).inserted }
    }

    /// 地点那一行：1 个场景放场景名；多个场景在同一个街区就放街区名，否则放“3 个场景”
    private static func placeLine(_ day: [Scan]) -> [HeadlinePiece] {
        if day.count == 1, let scan = day.first {
            return [HomeHeroContent.place(symbol: scan.scene.iconName, title: scan.displayTitle, placeName: scan.placeName, suffix: placeSuffix(many: false))]
        }
        if let neighborhood = neighborhood(of: day) {
            return [.place(symbol: "mappin.and.ellipse", highlight: neighborhood, rest: placeSuffix(many: false))]
        }
        return [.place(symbol: "mappin.and.ellipse", highlight: String(localized: "\(day.count) 个场景", comment: "Home headline, place line when the photos come from several scenes (inside a white capsule)"), rest: placeSuffix(many: false))]
    }

    private static func pickedUp(_ count: Int) -> [HeadlinePiece] {
        HeadlinePiece.phrase(String(localized: "捡到 **\(count)** 个词", comment: "Home headline; follows the place line; **N** gets a highlighter mark"))
    }

    /// 今天在 [公交站] 捡到 [5 个词]
    private func todayHero(_ day: [Scan]) -> HomeHeroContent {
        let dayWords = Self.words(of: day)
        return HomeHeroContent(
            mood: .today,
            label: "Nice find!",
            lines: [[Self.whereCaption(day)], Self.placeLine(day), Self.pickedUp(dayWords.count)],
            chips: dayWords.prefix(4).map { .word($0) },
            chipsNote: nil,
            // 示例照片不算进某一天的记录，直接学这张照片上的词
            action: day[0].isSamplePhoto ? .studyScan(day[0].id) : .studyDay(day[0].createdAt),
            actionTitle: String(localized: "学这 \(dayWords.count) 个词"),
            actionSymbol: "arrow.right",
            photos: day
        )
    }

    /// 周六在 [公交站] 捡到 [5 个词]；有要复习的就“测一测”，没有就出去逛逛
    private func recentHero(_ day: [Scan]) -> HomeHeroContent {
        let dayWords = Self.words(of: day)
        let plan = plan
        let byID = Dictionary(words.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let due = (plan.reviewIDs + plan.newIDs).compactMap { byID[$0] }
        let lines = [[Self.whereCaption(day)], Self.placeLine(day), Self.pickedUp(dayWords.count)]
        if due.isEmpty {
            return HomeHeroContent(
                mood: .recent,
                label: "Nice find!",
                lines: lines,
                chips: dayWords.prefix(4).map { .word($0) },
                chipsNote: nil,
                action: .scan,
                actionTitle: String(localized: "出去逛逛"),
                actionSymbol: "camera",
                photos: day
            )
        }
        return HomeHeroContent(
            mood: .recent,
            label: "Still remember?",
            lines: lines,
            // 胶囊里放英文原词（点开是单词详情），先想想意思再去测
            chips: due.prefix(4).map { .word($0) },
            chipsNote: String(localized: "还记得它们是什么意思吗？", comment: "Home hero note above the English words due for review"),
            action: .study,
            actionTitle: String(localized: "测一测", comment: "Button: quiz yourself"),
            actionSymbol: "arrow.right",
            photos: day
        )
    }

    /// 上次是 9 月 20 日 / 在 [公交站] / 捡到 [5 个词]，好久不见
    private func awayHero(_ day: [Scan]) -> HomeHeroContent {
        let dayWords = Self.words(of: day)
        let date = HomeDates.dateText(for: day[0].createdAt)
        let neighborhood = Self.captionNeighborhood(of: day)
        let when = neighborhood.map {
            String(localized: "上次是 \(date)，在 \($0) 的", comment: "Home headline line 1 when the user hasn't scanned for over a week, with the suburb where the photo was taken; followed by a place on the next line. Arguments: a date like Sep 20, a suburb like Ponsonby")
        } ?? String(localized: "上次是 \(date)，在", comment: "Home headline line 1 when the user hasn't scanned for over a week; followed by a place on the next line. The argument is a date like Sep 20")
        return HomeHeroContent(
            mood: .away,
            label: "Miss you!",
            lines: [[.caption(when, place: neighborhood)], Self.placeLine(day), Self.pickedUp(dayWords.count)],
            chips: dayWords.prefix(4).map { .word($0) },
            chipsNote: String(localized: "好久不见，出去拍一张？"),
            action: .scan,
            actionTitle: String(localized: "出去逛逛"),
            actionSymbol: "camera",
            photos: day
        )
    }

    /// 第一次可以直接试用离线场景，也可以拍自己的照片。
    private var emptyHero: HomeHeroContent {
        HomeHeroContent(
            mood: .empty,
            label: "Go explore!",
            lines: [[.caption(String(localized: "从身边开始"))], [.text(String(localized: "今天发现了什么？")), .emoji("👀")]],
            chips: SampleScene.allCases.map { .sample($0) },
            chipsNote: String(localized: "试试示例场景"),
            action: .scan,
            actionTitle: String(localized: "拍张照片"),
            actionSymbol: "camera",
            photos: []
        )
    }

    /// 句子第一行；街区名已经放进下一行的胶囊（多个场景）就不再写
    private static func whereCaption(_ day: [Scan]) -> HeadlinePiece {
        // 说一说的场景不是“在”哪里：刚刚聊到 [看牙医]
        if day.count == 1, day[0].isVoice {
            let when = HomeDates.whenPhrase(for: day[0].createdAt)
            return .caption(String(localized: "hero.whenTalking", defaultValue: "\(when)聊到", comment: "Home headline line 1 when the words came from something the user said into the app (not a photo), followed by the topic in a white capsule (e.g. 'Just now, talking about' + [dentist visit]). The argument is Just now / Today / Yesterday / a weekday / a date"))
        }
        if day.count > 1, neighborhood(of: day) != nil {
            let when = HomeDates.whenPhrase(for: day[0].createdAt)
            return .caption(String(localized: "hero.whenIn", defaultValue: "\(when)在", comment: "Home headline line 1 when the next line is a suburb in a white capsule (e.g. 'Just now in' + [Ponsonby]). The argument is Just now / Today / Yesterday / a weekday / a date"))
        }
        let neighborhood = captionNeighborhood(of: day)
        return .caption(whereCaption(day[0].createdAt, neighborhood: neighborhood), place: neighborhood)
    }

    /// 只有一个场景时街区名写在第一行；多个场景时它在胶囊里
    private static func captionNeighborhood(of day: [Scan]) -> String? {
        day.count == 1 ? neighborhood(of: day) : nil
    }

    /// 句子第一行：刚刚在 / 昨天在 / Yesterday at
    private static func whereCaption(_ date: Date, neighborhood: String?) -> String {
        let when = HomeDates.whenPhrase(for: date)
        if let neighborhood {
            return String(localized: "\(when)在 \(neighborhood) 的", comment: "Home headline line 1 with the suburb where the photo was taken, followed by a place on the next line (e.g. 'Just now in Ponsonby, at'). Arguments: Just now / Today / Yesterday / a weekday / a date, then a suburb like Ponsonby")
        }
        return String(localized: "\(when)在", comment: "Home headline line 1, followed by a place on the next line. The argument is Just now / Today / Yesterday / a weekday / a date")
    }

    /// 那天的照片都在同一个街区才写街区名（拍了好几个街区就不写）
    static func neighborhood(of day: [Scan]) -> String? {
        HomeHeroContent.sharedNeighborhood(day.map(\.neighborhood))
    }

    /// 地点胶囊后面接的小尾巴：中文不需要（或“等”），日文“で”，韩文“에서”
    private static func placeSuffix(many: Bool) -> String {
        many
            ? String(localized: "hero.placeSuffix.many", defaultValue: " 等", comment: "Appended after the place name when the words come from several places (e.g. ' etc.'). Keep the leading space if your language needs it")
            : String(localized: "hero.placeSuffix.one", defaultValue: " ", comment: "Appended after the place name, e.g. a particle like で or 에서. A single space means nothing")
    }

    /// 胶囊里放得下的简短释义：取第一个义项。
    /// 中日韩最多 8 个字；拉丁文字最多 18 个字符，并在单词边界截断
    static func shortGloss(_ gloss: String) -> String? {
        let first = gloss.split(whereSeparator: { "；;，,、/".contains($0) }).first.map(String.init) ?? gloss
        let trimmed = first.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let usesCharacters = trimmed.range(of: #"[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}]"#, options: .regularExpression) != nil
        let limit = usesCharacters ? 8 : 18
        guard trimmed.count > limit else { return trimmed }
        var cut = String(trimmed.prefix(limit))
        let endsMidWord = !(trimmed.dropFirst(limit).first?.isWhitespace ?? true)
        if !usesCharacters, endsMidWord, let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) >= limit / 3 {
            cut = String(cut[..<space])
        }
        return cut.trimmingCharacters(in: .whitespaces) + "…"
    }

    // MARK: - 动作

    private func perform(_ action: HomeHeroAction) {
        switch action {
        case .openScan(let scan): path.append(scan)
        case .openWord(let word): path.append(word)
        case .study: coordinator.startStudy()
        case .studyDay(let day): coordinator.startStudy(.day(day))
        case .studyScan(let id): coordinator.startStudy(.scan(id))
        case .scan: coordinator.startScan()
        case .openSample(let sample): coordinator.sampleScene = sample
        }
    }
}
