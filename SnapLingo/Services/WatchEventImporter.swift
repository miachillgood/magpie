import Foundation
import SwiftData

/// 即使用户随后删除词条或撤销记录，重试也不会再添加一次。
@Model
final class WatchSyncReceipt {
    var eventID: UUID = UUID()

    init(eventID: UUID) {
        self.eventID = eventID
    }
}

@MainActor
enum WatchEventImporter {
    /// 在主上下文同步完成，打开中的学习卡也能立即看到新排期。
    /// 返回值表示词库是否改变。只要没有抛错，就可以给手表回执。
    static func apply(_ event: WatchEvent, context: ModelContext, calendar: Calendar = .current) throws -> Bool {
        if context.hasChanges { try context.save() }
        let id = event.id
        guard try context.fetchCount(FetchDescriptor<WatchSyncReceipt>(predicate: #Predicate { $0.eventID == id })) == 0 else {
            return false
        }
        // 清空词库由独立的写入上下文完成，避免读取主上下文里过期的设置。
        let reader = ModelContext(context.container)
        let settings = try reader.fetch(FetchDescriptor<UserSettings>(sortBy: [SortDescriptor(\.createdAt)])).first
        let reset = settings?.watchResetAt ?? .distantPast
        do {
            let changed: Bool
            switch event {
            case .rating(let rating) where rating.reviewedAt > reset:
                changed = try ReviewApplier.stage(rating, context: context, calendar: calendar)
            case .phrase(let phrase) where (phrase.savedAt ?? .distantPast) > reset || settings?.watchResetAt == nil:
                WordLibrary.addPhrase(phrase.phrasing, situation: phrase.situation, context: context, save: false)
                changed = true
            default:
                changed = false
            }
            context.insert(WatchSyncReceipt(eventID: id))
            try context.save()
            return changed
        } catch {
            context.rollback()
            throw error
        }
    }
}
