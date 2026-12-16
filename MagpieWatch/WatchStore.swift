import Foundation
import WatchConnectivity

@Observable
final class WatchStore: NSObject, WCSessionDelegate {
    static let shared = WatchStore()
    private var disk: WatchDisk
    private var retry: Task<Void, Never>?
    // 撤销期间只保存在本地。进程重启后撤销窗口已结束，可以直接补发。
    private var heldMastery: UUID?
    var saveFailed = false
    private(set) var today = Date()

    private override init() {
        let defaults = UserDefaults.standard
        let legacy = WatchCache(
            snapshot: WatchSync.decode(WatchSnapshot.self, from: defaults.data(forKey: "watchSnapshot")),
            done: Set((defaults.stringArray(forKey: "watchDone") ?? []).compactMap(UUID.init(uuidString:))),
            doneDay: defaults.object(forKey: "watchDoneDay") as? Date
        )
        disk = WatchDisk(url: URL.applicationSupportDirectory.appending(path: "watch-cache.json"), legacy: legacy)
        super.init()
        saveFailed = disk.unreadable
    }

    var snapshot: WatchSnapshot? { disk.cache.snapshot }
    var remaining: [WatchCard] { disk.cache.remaining(on: today) }
    var hasTodaysPlan: Bool { snapshot?.isCurrent(now: today) == true }
    var pendingCount: Int { disk.cache.pending.count }
    var lastAcknowledged: Date? { disk.cache.lastAcknowledged }

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func commit(_ value: WatchCache) -> Bool {
        do {
            try disk.commit(value)
            return true
        } catch {
            saveFailed = true
            return false
        }
    }

    func record(_ card: WatchCard, ratingRaw: Int, at date: Date = Date()) -> UUID? {
        let rating = WatchRating(id: UUID(), wordID: card.id, ratingRaw: ratingRaw, reviewedAt: date)
        var next = disk.cache
        next.queue(.rating(rating))
        guard commit(next) else { return nil }
        if ratingRaw == 5 { heldMastery = rating.id }
        today = date
        flush()
        return rating.id
    }

    func cancelMastery(_ id: UUID, restoreCard: Bool) -> Bool {
        var next = disk.cache
        guard next.cancelMastery(id, restoreCard: restoreCard) else { return false }
        guard commit(next) else { return false }
        heldMastery = nil
        return true
    }

    func finishMastery(_ id: UUID) {
        guard heldMastery == id else { return }
        heldMastery = nil
        flush()
    }

    func addPhrase(_ phrasing: Phrasing, situation: String) -> Bool {
        var next = disk.cache
        next.queue(.phrase(WatchPhrase(id: UUID(), phrasing: phrasing, situation: situation, savedAt: Date())))
        guard commit(next) else { return false }
        flush()
        return true
    }

    func foreground(_ active: Bool) {
        retry?.cancel()
        guard active else { return }
        today = Date()
        flush()
        retry = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                self?.today = Date()
                self?.flush()
            }
        }
    }

    func flush() {
        guard WCSession.isSupported(), !disk.unreadable else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        for event in disk.cache.pending where event.id != heldMastery {
            guard let payload = event.wireData else { continue }
            WatchTransport.send(payload.data, key: payload.key, id: event.id, session: session)
        }
    }

    private func apply(_ data: Data) {
        guard let snapshot = WatchSync.decode(WatchSnapshot.self, from: data) else { return }
        var next = disk.cache
        guard next.apply(snapshot), commit(next) else { return }
        if let id = snapshot.id,
           let receipt = WatchSync.encode(WatchDeckReceipt(id: id, count: snapshot.cards.count)) {
            WatchTransport.send(receipt, key: WatchSync.receiptKey, id: id, session: .default)
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let data = session.receivedApplicationContext[WatchSync.snapshotKey] as? Data
        Task { @MainActor in
            if let data { self.apply(data) }
            self.flush()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { Task { @MainActor in self.flush() } }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext[WatchSync.snapshotKey] as? Data else { return }
        Task { @MainActor in self.apply(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        acknowledge(message)
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        acknowledge(userInfo)
    }

    nonisolated private func acknowledge(_ payload: [String: Any]) {
        guard let id = WatchSync.decode(UUID.self, from: payload[WatchSync.acknowledgementKey] as? Data) else { return }
        Task { @MainActor in
            var next = self.disk.cache
            guard next.pending.contains(where: { $0.id == id }) else { return }
            next.acknowledge(id)
            _ = self.commit(next)
        }
    }
}
