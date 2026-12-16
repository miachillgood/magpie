import Foundation

/// 延用旧版的 rating/phrase 消息，重试时始终使用原来的事件 ID。
nonisolated enum WatchEvent: Codable, Hashable, Identifiable, Sendable {
    case rating(WatchRating)
    case phrase(WatchPhrase)

    var id: UUID {
        switch self {
        case .rating(let rating): rating.id
        case .phrase(let phrase): phrase.id
        }
    }

    var wireData: (key: String, data: Data)? {
        switch self {
        case .rating(let rating): WatchSync.encode(rating).map { (WatchSync.ratingKey, $0) }
        case .phrase(let phrase): WatchSync.encode(phrase).map { (WatchSync.phraseKey, $0) }
        }
    }

    init?(payload: [String: Any]) {
        if let rating = WatchSync.decode(WatchRating.self, from: payload[WatchSync.ratingKey] as? Data) {
            self = .rating(rating)
        } else if let phrase = WatchSync.decode(WatchPhrase.self, from: payload[WatchSync.phraseKey] as? Data) {
            self = .phrase(phrase)
        } else { return nil }
    }
}

nonisolated struct WatchDeckReceipt: Codable, Sendable, Equatable {
    let id: UUID
    let count: Int
}

/// 同一份原子文件里同时记录已完成的卡片和未确认的事件。
nonisolated struct WatchCache: Codable, Equatable, Sendable {
    var snapshot: WatchSnapshot?
    var done: Set<UUID> = []
    var doneDay: Date?
    var pending: [WatchEvent] = []
    var lastAcknowledged: Date?

    func remaining(on date: Date = Date(), calendar: Calendar = .current) -> [WatchCard] {
        guard let snapshot, snapshot.isCurrent(now: date, calendar: calendar) else { return [] }
        guard let doneDay, calendar.isDate(doneDay, inSameDayAs: date) else { return snapshot.cards }
        return snapshot.cards.filter { !done.contains($0.id) }
    }

    mutating func apply(_ incoming: WatchSnapshot) -> Bool {
        if let latest = snapshot?.createdAt {
            guard let date = incoming.createdAt, date >= latest else { return false }
        }
        snapshot = incoming
        return true
    }

    mutating func queue(_ event: WatchEvent, calendar: Calendar = .current) {
        guard !pending.contains(where: { $0.id == event.id }) else { return }
        if case .rating(let rating) = event {
            let day = calendar.startOfDay(for: rating.reviewedAt)
            if doneDay != day { doneDay = day; done = [] }
            done.insert(rating.wordID)
        }
        pending.append(event)
    }

    mutating func acknowledge(_ id: UUID, now: Date = Date()) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        pending.remove(at: index)
        lastAcknowledged = now
    }

    mutating func cancelMastery(_ id: UUID, restoreCard: Bool) -> Bool {
        guard let index = pending.firstIndex(where: { $0.id == id }),
              case .rating(let rating) = pending[index], rating.ratingRaw == 5 else { return false }
        pending.remove(at: index)
        if restoreCard { done.remove(rating.wordID) }
        return true
    }
}

/// 文件损坏时拒绝写入，避免用空队列覆盖尚未同步的数据。
nonisolated struct WatchDisk {
    let url: URL
    private(set) var cache: WatchCache
    private(set) var unreadable = false

    init(url: URL, legacy: WatchCache = WatchCache()) {
        self.url = url
        cache = legacy
        do {
            cache = try JSONDecoder().decode(WatchCache.self, from: Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // 首次运行或从 UserDefaults 升级。
        } catch {
            unreadable = true
        }
    }

    mutating func commit(_ value: WatchCache) throws {
        guard !unreadable else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        cache = value
    }
}
