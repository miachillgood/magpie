import Foundation
import SwiftData
import WatchConnectivity

@Observable
final class WatchBridge: NSObject, WCSessionDelegate {
    static let shared = WatchBridge()
    enum Status: Equatable {
        case connecting, unpaired, missingApp, pending, confirmed(Date, Int), failed
    }

    private(set) var folderID = UserDefaults.standard.string(forKey: "watch.folder").flatMap(UUID.init(uuidString:))
    private(set) var status: Status = .connecting
    private var container: ModelContainer?
    private var lastSent: WatchSnapshot?
    private var awaiting: WatchDeckReceipt?
    private var refreshTask: Task<Void, Never>?
    private var session: WCSession? { WCSession.isSupported() ? .default : nil }

    func start(container: ModelContainer) {
        self.container = container
        guard let session else { status = .unpaired; return }
        session.delegate = self
        session.activate()
        // 编辑文件夹不一定改变今日计划，也要更新手表。
        NotificationCenter.default.addObserver(self, selector: #selector(librarySaved(_:)), name: ModelContext.didSave, object: nil)
    }

    @objc nonisolated private func librarySaved(_ notification: Notification) {
        Task { @MainActor in
            guard self.folderID != nil else { return }
            self.refreshTask?.cancel()
            self.refreshTask = Task {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                if let container = self.container {
                    StudyReminder.refresh(context: ModelContext(container))
                }
            }
        }
    }

    func select(_ id: UUID?) {
        folderID = id
        UserDefaults.standard.set(id?.uuidString, forKey: "watch.folder")
        sync()
    }

    func sync() {
        guard let container else { return }
        lastSent = nil
        awaiting = nil
        if let session, session.activationState == .notActivated {
            status = .connecting
            session.activate()
            return
        }
        StudyReminder.refresh(context: ModelContext(container))
    }

    func push(plan: DailyPlan, words: [VocabWord], accent: String, nativeName: String, now: Date = Date()) {
        guard let session, session.activationState == .activated else { return }
        guard session.isPaired else { status = .unpaired; return }
        guard session.isWatchAppInstalled else { status = .missingApp; return }
        do {
            let deck: WatchSnapshot
            if let folderID {
                guard let container else { return }
                let reader = ModelContext(container)
                var folder = try reader.fetch(FetchDescriptor<WordFolder>(predicate: #Predicate { $0.id == folderID })).first
                if folder == nil {
                    // 删除所选文件夹时清空手表，不能悄悄切回整个今日计划。
                    folder = WordFolder(name: String(localized: "词夹已删除"))
                    folder?.id = folderID
                }
                deck = withExtendedLifetime(reader) {
                    Self.snapshot(plan: plan, words: words, accent: accent, nativeName: nativeName, now: now, folder: folder)
                }
            } else {
                deck = Self.snapshot(plan: plan, words: words, accent: accent, nativeName: nativeName, now: now)
            }
            guard deck != lastSent else { return }
            var outgoing = deck
            let id = UUID()
            outgoing.id = id
            outgoing.createdAt = now
            guard let data = WatchSync.encode(outgoing), data.count <= WatchSync.byteLimit else {
                status = .failed
                return
            }
            try session.updateApplicationContext([WatchSync.snapshotKey: data])
            lastSent = deck
            awaiting = WatchDeckReceipt(id: id, count: outgoing.cards.count)
            status = .pending
        } catch {
            status = .failed
        }
    }

    static func snapshot(plan: DailyPlan, words: [VocabWord], accent: String, nativeName: String = "", now: Date = Date(),
                         calendar: Calendar = .current, folder: WordFolder? = nil) -> WatchSnapshot {
        let today = calendar.startOfDay(for: now)
        let ordered: [VocabWord]
        if let folder {
            func priority(_ word: VocabWord) -> Int {
                word.state == .new ? 1 : (word.dueDate <= today ? 0 : 2)
            }
            var seen = Set<UUID>()
            let candidates = folder.words.filter { word in
                !word.excludedFromReview && seen.insert(word.id).inserted &&
                !(word.lastReviewedAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false)
            }.sorted {
                (priority($0), $0.dueDate, $0.addedAt, $0.id.uuidString) < (priority($1), $1.dueDate, $1.addedAt, $1.id.uuidString)
            }
            ordered = Array(candidates.prefix(WatchSync.folderLimit))
        } else {
            let byID = Dictionary(words.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            ordered = (plan.reviewIDs + plan.newIDs).prefix(WatchSync.maxCards).compactMap { byID[$0] }
        }
        let newIDs = Set(plan.newIDs)
        let cards = ordered.map { word in
            WatchCard(id: word.id, word: String(word.word.prefix(300)), phonetic: String(word.phonetic.prefix(120)),
                      meaning: String((word.gloss.isEmpty ? word.explanation : word.gloss).prefix(400)),
                      example: String(word.exampleSentence.prefix(400)), exampleTranslation: String(word.exampleTranslation.prefix(400)),
                      isNew: folder == nil ? newIDs.contains(word.id) : word.state == .new)
        }
        var deck = WatchSnapshot(day: today, cards: [], accent: accent, aiAllowed: AIConsent.isGranted,
                                 nativeName: nativeName, folderID: folder?.id, folderName: folder.map { String($0.name.prefix(100)) })
        // 按编码后的字节数控制大小，留出快照 ID 和时间戳的空间。
        var size = (WatchSync.encode(deck)?.count ?? 0) + 200
        for card in cards {
            guard let data = WatchSync.encode(card) else { continue }
            size += data.count + 1
            guard size <= WatchSync.byteLimit else { break }
            deck.cards.append(card)
        }
        return deck
    }

    private func receive(_ event: WatchEvent) {
        guard let context = container?.mainContext else { return }
        do {
            let changed = try WatchEventImporter.apply(event, context: context)
            if let data = WatchSync.encode(event.id), let session {
                WatchTransport.send(data, key: WatchSync.acknowledgementKey, id: event.id, session: session)
            }
            if changed { StudyReminder.refresh(context: context) }
        } catch {
            // 不回执，手表保留原始事件并稍后重试。
            status = .failed
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if error != nil { self.status = .failed } else { self.sync() }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.sync() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in
            if self.status == .pending || self.status == .failed { self.sync() }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo)
    }

    nonisolated private func handle(_ payload: [String: Any]) {
        if let event = WatchEvent(payload: payload) {
            Task { @MainActor in self.receive(event) }
        } else if let receipt = WatchSync.decode(WatchDeckReceipt.self, from: payload[WatchSync.receiptKey] as? Data) {
            Task { @MainActor in
                guard receipt == self.awaiting else { return }
                self.awaiting = nil
                self.status = .confirmed(Date(), receipt.count)
            }
        }
    }
}
