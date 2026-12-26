import SwiftUI
import SwiftData

struct WatchSettingsView: View {
    @Query(sort: \WordFolder.lastUsedAt, order: .reverse) private var folders: [WordFolder]
    private let bridge = WatchBridge.shared
    @State private var previewID: UUID?

    private var selection: Binding<UUID?> {
        Binding {
            SnapLingoApp.isDemoPreview ? previewID : bridge.folderID
        } set: { id in
            if SnapLingoApp.isDemoPreview { previewID = id }
            else { bridge.select(id) }
        }
    }

    var body: some View {
        Form {
            Section {
                Picker("同步内容", selection: selection) {
                    Text("今日计划").tag(nil as UUID?)
                    if let id = selection.wrappedValue, !folders.contains(where: { $0.id == id }) {
                        Text("词夹已删除").tag(Optional(id))
                    }
                    ForEach(folders) { folder in
                        Text(verbatim: folder.name).tag(Optional(folder.id))
                    }
                }
            } footer: {
                Text("词夹最多同步 50 个词，优先到期词和新词。今天已复习或已移出复习的词会跳过。")
            }

            Section {
                switch SnapLingoApp.isDemoPreview ? .unpaired : bridge.status {
                case .connecting: Text("正在连接手表…")
                case .unpaired: Text("未配对 Apple Watch")
                case .missingApp: Text("请在 Apple Watch 上安装 Pickle")
                case .pending: Text("等待手表确认")
                case .failed: Text("同步失败，请重试")
                case .confirmed(let date, let count):
                    LabeledContent("手表已收到 \(count) 张卡片") {
                        Text(date, style: .time)
                    }
                }
                Button("立即同步") { bridge.sync() }
                    .disabled(SnapLingoApp.isDemoPreview || bridge.status == .unpaired || bridge.status == .missingApp)
            } footer: {
                Text("手表可以离线复习。恢复连接后，评分和收藏的表达会自动同步到 iPhone。")
            }
        }
        .navigationTitle("Apple Watch")
        .navigationBarTitleDisplayMode(.inline)
    }
}
