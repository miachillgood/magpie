import Foundation
import WatchConnectivity

/// 传输完成只说明系统交付过消息。只有对方应用的回执才能删除本地事件。
@MainActor enum WatchTransport {
    static func send(_ data: Data, key: String, id: UUID, session: WCSession) {
        guard session.activationState == .activated else { return }
        let transferID = key + "-" + id.uuidString
        let payload: [String: Any] = [key: data, WatchSync.transferID: transferID]
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { _ in
                Task { @MainActor in queue(data, key: key, transferID: transferID, session: session) }
            }
        } else {
            queue(data, key: key, transferID: transferID, session: session)
        }
    }

    private static func queue(_ data: Data, key: String, transferID: String, session: WCSession) {
        guard session.activationState == .activated,
              !session.outstandingUserInfoTransfers.contains(where: {
                  $0.userInfo[WatchSync.transferID] as? String == transferID
              }) else { return }
        session.transferUserInfo([key: data, WatchSync.transferID: transferID])
    }
}
