//
//  PickleWidgetsBundle.swift
//  PickleWidgets
//
//  桌面和锁屏小组件（充电横放时的「待机显示」也用它们），以及控制中心 / 操作按钮。
//

import AppIntents
import SwiftUI
import WidgetKit

@main
struct PickleWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WordWidget()
        ReviewWidget()
        SayItControl()
        CameraControl()
    }
}

// MARK: - 捡到的词

nonisolated struct WordEntry: TimelineEntry {
    var date: Date
    var card: WatchCard?
    var theme: String
}

nonisolated struct WordProvider: TimelineProvider {
    func placeholder(in context: Context) -> WordEntry {
        WordEntry(date: Date(), card: .sample, theme: "stone")
    }

    func getSnapshot(in context: Context, completion: @escaping (WordEntry) -> Void) {
        let snapshot = WidgetStore.load()
        completion(WordEntry(date: Date(), card: cards(snapshot).first ?? (context.isPreview ? .sample : nil), theme: snapshot.theme))
    }

    /// 每两小时换一个词，一次排好一天
    func getTimeline(in context: Context, completion: @escaping (Timeline<WordEntry>) -> Void) {
        let snapshot = WidgetStore.load().current()
        let cards = cards(snapshot)
        guard !cards.isEmpty else {
            completion(Timeline(entries: [WordEntry(date: Date(), card: nil, theme: snapshot.theme)], policy: .never))
            return
        }
        let hour = Calendar.current.dateInterval(of: .hour, for: Date())?.start ?? Date()
        let turn = Int(hour.timeIntervalSince1970 / 7200)
        let entries = (0..<12).map { step in
            WordEntry(date: step == 0 ? Date() : hour.addingTimeInterval(Double(step) * 7200),
                      card: cards[(turn + step) % cards.count], theme: snapshot.theme)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func cards(_ snapshot: WidgetSnapshot) -> [WatchCard] {
        snapshot.due.isEmpty ? snapshot.recent : snapshot.due
    }
}

struct WordWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetStore.wordKind, provider: WordProvider()) { entry in
            WordWidgetView(entry: entry)
        }
        .configurationDisplayName(Text("捡到的词", comment: "Widget name in the widget gallery"))
        .description(Text("隔一会儿换一个你捡到的词，看一眼就记一次。", comment: "Widget description in the widget gallery"))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

private struct WordWidgetView: View {
    var entry: WordEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let colors = PickleColors(theme: entry.theme)
        Group {
            switch family {
            case .accessoryInline:
                Text(verbatim: entry.card.map { "\($0.word) · \($0.meaning)" } ?? "Pickle")
            case .accessoryRectangular: WordAccessoryRectangular(card: entry.card)
            case .systemMedium: WordWidgetMedium(card: entry.card)
            default: WordWidgetSmall(card: entry.card)
            }
        }
        .environment(\.pickle, colors)
        .containerBackground(colors.paper, for: .widget)
        .widgetURL((entry.card.map { PickleLink.word($0.id) } ?? .home).url)
    }
}

// MARK: - 直接复习

nonisolated struct ReviewEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot
    var revealed: Bool
}

nonisolated struct ReviewProvider: TimelineProvider {
    func placeholder(in context: Context) -> ReviewEntry {
        ReviewEntry(date: Date(), snapshot: .sample, revealed: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (ReviewEntry) -> Void) {
        completion(context.isPreview && WidgetStore.load().due.isEmpty ? placeholder(in: context) : entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ReviewEntry>) -> Void) {
        // 过了零点换成新的一天
        let tomorrow = Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: 0, minute: 1), matchingPolicy: .nextTime)
        completion(Timeline(entries: [entry()], policy: tomorrow.map { .after($0) } ?? .atEnd))
    }

    private func entry() -> ReviewEntry {
        let snapshot = WidgetStore.load().current()
        return ReviewEntry(date: Date(), snapshot: snapshot, revealed: snapshot.due.first.map { $0.id == WidgetStore.revealedID } ?? false)
    }
}

struct ReviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetStore.reviewKind, provider: ReviewProvider()) { entry in
            ReviewWidgetView(entry: entry)
        }
        .configurationDisplayName(Text("顺手复习", comment: "Widget name in the widget gallery: review words right on the home screen"))
        .description(Text("在桌面上点一下就复习一个词，不用打开 app。", comment: "Widget description in the widget gallery"))
        .supportedFamilies([.systemMedium, .accessoryCircular])
    }
}

private struct ReviewWidgetView: View {
    var entry: ReviewEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let colors = PickleColors(theme: entry.snapshot.theme)
        Group {
            if family == .accessoryCircular {
                ReviewAccessoryCircular(done: entry.snapshot.done, total: entry.snapshot.total)
            } else {
                ReviewWidgetMedium(card: entry.snapshot.due.first, revealed: entry.revealed, remaining: entry.snapshot.due.count)
            }
        }
        .environment(\.pickle, colors)
        .containerBackground(colors.paper, for: .widget)
        .widgetURL(PickleLink.review.url)
    }
}

// MARK: - 控制中心、锁屏底部、操作按钮

struct SayItControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "PickleSayIt") {
            ControlWidgetButton(action: SayItIntent()) {
                Label("怎么说？", systemImage: "waveform")
            }
        }
        .displayName("怎么说？")
        .description("话到嘴边不会说，按一下就能问。")
    }
}

struct CameraControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "PickleCamera") {
            ControlWidgetButton(action: OpenCameraIntent()) {
                Label("捡一个词", systemImage: "camera")
            }
        }
        .displayName("捡一个词")
        .description("打开相机，拍下身边的英文。")
    }
}

// MARK: - 小组件库里的样子

nonisolated extension WatchCard {
    static let sample = WatchCard(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, word: "sourdough", phonetic: "/ˈsaʊədəʊ/",
                                  meaning: String(localized: "酸种面包"), example: "I'd like a loaf of sourdough, please.", exampleTranslation: "", isNew: false)
}

nonisolated extension WidgetSnapshot {
    static let sample = WidgetSnapshot(day: Date(), theme: "stone", due: [.sample], recent: [.sample], done: 3, total: 8)
}
