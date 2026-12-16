import SwiftUI
import SwiftData

enum TimelineEntry: Identifiable {
    case photo(Scan), text(LearningRecord)
    var id: UUID { switch self { case .photo(let scan): scan.id; case .text(let record): record.id } }
    var date: Date { switch self { case .photo(let scan): scan.createdAt; case .text(let record): record.createdAt } }
    static func merged(scans: [Scan], records: [LearningRecord]) -> [TimelineEntry] {
        (scans.map(Self.photo) + records.map(Self.text)).sorted { $0.date > $1.date }
    }
}

extension LearningRecord {
    var displayKind: LocalizedStringKey {
        switch kind {
        case "import": "导入词集"
        case "lookup": "查词"
        default: "这个怎么说"
        }
    }

    var symbol: String {
        switch kind {
        case "import": "books.vertical"
        case "lookup": "magnifyingglass"
        default: inputSource == "speech" ? "mic" : "text.bubble"
        }
    }
}

struct RecordCard: View {
    let record: LearningRecord
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(record.displayKind, systemImage: record.symbol)
                Spacer()
                Text(record.createdAt, style: .time)
            }
                .font(.caption.weight(.semibold)).foregroundStyle(Theme.homeMuted)
            Text(verbatim: record.title).font(.headline).lineLimit(3)
            if record.kind == "import" {
                Text("新增 \(record.newCount) 个词 · \(record.existingCount) 个词已在词库").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text(record.words.map(\.word).joined(separator: " · ")).font(.subheadline).lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18).background(Theme.card, in: .rect(cornerRadius: 18))
        .foregroundStyle(Theme.homeInk)
    }
}

struct RecordDetailView: View {
    let record: LearningRecord
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var folders: [WordFolder]
    @State private var deleting = false
    @State private var error: String?
    var body: some View {
        List {
            Section("当时怎么记下的") {
                Text(record.originalInput.isEmpty ? record.title : record.originalInput)
                Text(record.createdAt, format: .dateTime.year().month().day().hour().minute()).foregroundStyle(.secondary)
                if let folder = folders.first(where: { $0.id == record.folderID }) {
                    NavigationLink("查看词夹") { CollectionWordsView(source: .folder(folder)) }
                }
            }
            Section("收下的词") {
                ForEach(record.words) { word in
                    NavigationLink { WordDetailView(word: word) } label: {
                        VStack(alignment: .leading) { Text(word.word).font(.headline); Text(word.meaning).foregroundStyle(.secondary) }
                    }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle(record.displayKind)
        .toolbar { Button("删除记录", systemImage: "trash") { deleting = true } }
        .confirmationDialog("删除这次记录？单词与学习进度会保留。", isPresented: $deleting, titleVisibility: .visible) {
            Button("删除记录", role: .destructive) {
                do {
                    try RecordLibrary.remove(id: record.id, container: context.container)
                    dismiss()
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}

struct ExpressionEntry: View {
    var body: some View {
        NavigationLink { SayItView() } label: {
            HStack {
                Image(systemName: "mic")
                VStack(alignment: .leading, spacing: 3) {
                    Text("这个怎么说？").font(.headline)
                    Text("说一说，或打字描述").font(.caption).foregroundStyle(Theme.homeMuted)
                }
                Spacer()
                Image(systemName: "chevron.right")
            }.padding(16).foregroundStyle(Theme.homeInk).background(Theme.card, in: .rect(cornerRadius: 18))
        }.buttonStyle(.plain)
    }
}
