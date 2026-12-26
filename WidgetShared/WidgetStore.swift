//
//  WidgetStore.swift
//  WidgetShared（App 和小组件两个 target 都编译这个文件夹）
//
//  App 和小组件怎么传数据：
//  - App → 小组件：今天要学的词 + 最近捡到的词 + 主题色，写成一个文件（WidgetSnapshot）
//  - 小组件 → App：在小组件上点的「忘了 / 记得」，一条评分一个文件，App 下次打开时导入，导入完删掉
//  排期只在 App 里算，和手表是同一套规矩（WatchRating）。
//

import Foundation

nonisolated struct WidgetSnapshot: Codable, Hashable, Sendable {
    /// 是哪一天的计划（那天的 0 点）
    var day: Date
    /// 主题色的名字（PicklePalette 里的 key）
    var theme: String
    /// 今天还没学完的词
    var due: [WatchCard]
    /// 最近捡到的词，今天没有要学的时候轮着显示
    var recent: [WatchCard]
    /// 今天已经学了几个、一共几个
    var done: Int
    var total: Int

    static let empty = WidgetSnapshot(day: .distantPast, theme: "stone", due: [], recent: [], done: 0, total: 0)

    /// 过了一天、App 还没打开过时：昨天剩下的今天照样要学，进度从 0 开始
    func current(now: Date = Date(), calendar: Calendar = .current) -> WidgetSnapshot {
        guard !calendar.isDate(day, inSameDayAs: now) else { return self }
        var copy = self
        copy.day = calendar.startOfDay(for: now)
        copy.done = 0
        copy.total = due.count
        return copy
    }
}

nonisolated enum WidgetStore {
    static let group = "group.name.Mia.SnapLingo"
    static let wordKind = "PickleWord"
    static let reviewKind = "PickleReview"
    static let maxDue = 30
    static let maxRecent = 12

    private static var directory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    private static var snapshotURL: URL? { directory?.appending(path: "widget-snapshot.json") }
    private static var ratingsURL: URL? { directory?.appending(path: "widget-ratings", directoryHint: .isDirectory) }

    static func load() -> WidgetSnapshot {
        guard let url = snapshotURL, let data = try? Data(contentsOf: url),
              let snapshot = WatchSync.decode(WidgetSnapshot.self, from: data) else { return .empty }
        return snapshot
    }

    @discardableResult
    static func save(_ snapshot: WidgetSnapshot) -> Bool {
        guard let url = snapshotURL, let data = WatchSync.encode(snapshot) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    // MARK: - 小组件上评的分

    static func queue(_ rating: WatchRating) {
        guard let folder = ratingsURL, let data = WatchSync.encode(rating) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appending(path: "\(rating.id.uuidString).json"), options: .atomic)
    }

    /// 还没导入的评分，早的在前
    static func pendingRatings() -> [WatchRating] {
        guard let folder = ratingsURL,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
        return files.compactMap { WatchSync.decode(WatchRating.self, from: try? Data(contentsOf: $0)) }
            .sorted { $0.reviewedAt < $1.reviewedAt }
    }

    static func remove(_ rating: WatchRating) {
        guard let folder = ratingsURL else { return }
        try? FileManager.default.removeItem(at: folder.appending(path: "\(rating.id.uuidString).json"))
    }

    // MARK: - 翻开的是哪一张

    private static var defaults: UserDefaults? { UserDefaults(suiteName: group) }

    static var revealedID: UUID? {
        get { defaults?.string(forKey: "widget.revealed").flatMap(UUID.init(uuidString:)) }
        set { defaults?.set(newValue?.uuidString, forKey: "widget.revealed") }
    }

    /// 记下评分，把这张卡从今天的列表里拿走；「忘了」的词 App 会重新排期
    static func rate(_ wordID: UUID, remembered: Bool, now: Date = Date()) {
        var snapshot = load().current(now: now)
        guard snapshot.due.contains(where: { $0.id == wordID }) else { return }
        queue(WatchRating(id: UUID(), wordID: wordID, ratingRaw: remembered ? 4 : 0, reviewedAt: now))
        snapshot.due.removeAll { $0.id == wordID }
        snapshot.done = min(snapshot.done + 1, max(snapshot.total, snapshot.done + 1))
        save(snapshot)
        revealedID = nil
    }
}

/// 从小组件点进 App 的地址
nonisolated enum PickleLink {
    case word(UUID)
    case review
    case home
    case sayIt
    case camera

    static let scheme = "pickle"

    var url: URL {
        switch self {
        case .word(let id): URL(string: "\(Self.scheme)://word/\(id.uuidString)")!
        case .review: URL(string: "\(Self.scheme)://review")!
        case .home: URL(string: "\(Self.scheme)://home")!
        case .sayIt: URL(string: "\(Self.scheme)://say")!
        case .camera: URL(string: "\(Self.scheme)://camera")!
        }
    }

    init?(_ url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        switch url.host() {
        case "word":
            guard let id = UUID(uuidString: url.lastPathComponent) else { return nil }
            self = .word(id)
        case "review": self = .review
        case "home": self = .home
        case "say": self = .sayIt
        case "camera": self = .camera
        default: return nil
        }
    }
}
