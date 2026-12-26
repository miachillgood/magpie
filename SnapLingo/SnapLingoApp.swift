//
//  SnapLingoApp.swift
//  SnapLingo
//
//  Created by Mia Miao on 13/04/2026.
//

import SwiftUI
import SwiftData
import UserNotifications

@main
struct SnapLingoApp: App {
    @State private var container: ModelContainer?
    @State private var coordinator: AppCoordinator

    init() {
        let coordinator = AppCoordinator()
        _coordinator = State(initialValue: coordinator)
        // 点每日提醒直接打开复习页
        NotificationRouter.shared.coordinator = coordinator
        // 控制中心、操作按钮、Siri 的动作由这里带到对应的页面
        PickleIntentRouter.open = { [weak coordinator] link in coordinator?.open(link) }
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        PickleFont.register()
        Typography.configureNavigationBar()
        _container = State(initialValue: try? Self.makeContainer())
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let container {
                    RootView()
                        .modelContainer(container)
                        .environment(coordinator)
                } else {
                    ContentUnavailableView {
                        Label("暂时无法打开词库", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text("已保留原来的数据。请检查设备存储空间，稍后重试。")
                    } actions: {
                        Button("重试") { container = try? Self.makeContainer() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .tint(Theme.brand)
        }
    }

    static let schema = Schema([
        Scan.self,
        VocabWord.self,
        ReviewLog.self,
        UserSettings.self,
        WordFamiliarity.self,
        WordFolder.self,
        LearningRecord.self,
        SavedWordPack.self,
        WatchSyncReceipt.self
    ])

    nonisolated static var isDemoPreview: Bool {
        #if DEBUG && targetEnvironment(simulator)
        let arguments = ProcessInfo.processInfo.arguments
        return ["-demoPreview", "-seedDemoData", "-emptyPreview", "-demoFolder", "-demoLanguage"]
            .contains(where: arguments.contains)
        #else
        false
        #endif
    }

    /// 只打开已有词库或首次创建。打开失败不能作为清除数据的依据。
    static func openLibrary(in directory: URL) throws -> ModelContainer {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "SnapLingo-v2.store")
        let configuration = ModelConfiguration("SnapLingo-v2", schema: schema, url: url)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    #if DEBUG
    static func previewLibrary() throws -> ModelContainer {
        let config = ModelConfiguration("MagpieDemo", schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: config)
        DemoData.applyLaunchArguments(to: container.mainContext, isPreview: true)
        return container
    }
    #endif

    private static func makeContainer() throws -> ModelContainer {
        #if DEBUG
        if isDemoPreview { return try previewLibrary() }
        #endif
        let container = try openLibrary(in: .applicationSupportDirectory)
        let migration = ModelContext(container)
        migration.autosaveEnabled = false
        try SpacedRepetitionMigration.run(context: migration)
        try MistakeBackfill.run(context: migration)
        // 第一版不带手表：要重新带上时，在这里 WatchBridge.shared.start(container: container)
        return container
    }
}
