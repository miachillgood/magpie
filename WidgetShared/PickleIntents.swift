//
//  PickleIntents.swift
//  WidgetShared
//
//  小组件上的按钮、控制中心和操作按钮用的动作。
//  「怎么说」和「拍一个」会打开 App；「看意思」「忘了 / 记得」直接在小组件上完成。
//

import AppIntents
import WidgetKit

/// App 启动时登记，动作要打开页面时交给它；在小组件进程里是空的
@MainActor
enum PickleIntentRouter {
    static var open: ((PickleLink) -> Void)?
}

struct SayItIntent: AppIntent {
    static let title: LocalizedStringResource = "怎么说？"
    static let description = IntentDescription("直接打开「怎么说」，说出你想表达的意思。")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PickleIntentRouter.open?(.sayIt)
        return .result()
    }
}

struct OpenCameraIntent: AppIntent {
    static let title: LocalizedStringResource = "捡一个词"
    static let description = IntentDescription("打开相机，拍下身边的英文。")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PickleIntentRouter.open?(.camera)
        return .result()
    }
}

/// 小组件：翻开看意思
struct RevealWordIntent: AppIntent {
    static let title: LocalizedStringResource = "看意思"
    static let isDiscoverable = false

    @Parameter(title: "单词") var wordID: String

    init() {}
    init(wordID: UUID) { self.wordID = wordID.uuidString }

    func perform() async throws -> some IntentResult {
        WidgetStore.revealedID = UUID(uuidString: wordID)
        return .result()
    }
}

/// 小组件：忘了 / 记得
struct RateWordIntent: AppIntent {
    static let title: LocalizedStringResource = "忘了 / 记得"
    static let isDiscoverable = false

    @Parameter(title: "单词") var wordID: String
    @Parameter(title: "记得") var remembered: Bool

    init() {}
    init(wordID: UUID, remembered: Bool) {
        self.wordID = wordID.uuidString
        self.remembered = remembered
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: wordID) { WidgetStore.rate(id, remembered: remembered) }
        return .result()
    }
}
