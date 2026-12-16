import SwiftUI

struct WeeklyEnglishCard: View {
    let summary: WeeklyEnglish
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            ViewThatFits(in: .horizontal) {
                HStack { heading; Spacer(); dates }
                VStack(alignment: .leading) { heading; dates }
            }
            if summary.added == 0 && summary.photos == 0 && summary.studied == 0 {
                Text("拍照、保存单词或复习后，这里会显示你的近七天总结。", tableName: "PhotoLearning")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 125), alignment: .leading)], alignment: .leading, spacing: 14) {
                    metric("词库新增", summary.added.formatted())
                    metric("生活照片", summary.photos.formatted())
                    metric("再次遇见", summary.repeats.count.formatted())
                    metric("最近答对 / 已学", "\(summary.remembered) / \(summary.studied)")
                }
                if let category = summary.topScene {
                    Divider()
                    HStack {
                        IconImage(name: category.iconName, size: 23)
                        Text("最常见的场景", tableName: "PhotoLearning")
                        Spacer()
                        Text(category.displayName).bold()
                    }.font(.subheadline)
                }
                if !summary.repeats.isEmpty {
                    DisclosureGroup(isExpanded: $expanded) {
                        ForEach(summary.repeats) { word in
                            HStack {
                                Text(word.word).bold()
                                Spacer()
                                Text(word.gloss).foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                            .padding(.vertical, 4)
                        }
                    } label: {
                        Text("再遇词清单", tableName: "PhotoLearning").font(.subheadline.bold())
                    }
                }
            }
        }
        .foregroundStyle(Theme.homeInk)
        .card()
    }

    private var heading: some View {
        Text("近七天的英语", tableName: "PhotoLearning")
            .font(.headline.weight(.heavy)).accessibilityAddTraits(.isHeader)
    }

    private var dates: some View {
        Text(summary.start..<summary.end, format: .interval.month(.abbreviated).day())
            .font(.caption).foregroundStyle(.secondary)
    }

    private func metric(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(.title2.bold().monospacedDigit())
            Text(label, tableName: "PhotoLearning").font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
