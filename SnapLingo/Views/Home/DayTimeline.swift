//
//  DayTimeline.swift
//  SnapLingo
//
//  每天的记录：先分这周、上周、再往前按月；一天一格，同一天去了几个地方就并排放几张。
//

import SwiftUI

// MARK: - 数据

/// 一天里的一个地方：同一个地点拍的几张照片算在一起
struct DayPlace: Identifiable {
    var id: String
    var title: String
    var scans: [Scan]

    var time: Date { scans.first?.createdAt ?? .distantPast }
    var words: [VocabWord] { PickleDay.unique(scans.flatMap(\.words)) }
}

struct PickleDay: Identifiable {
    var day: Date
    var places: [DayPlace]
    /// 没有照片的：说一说的场景、怎么说、查词、导入
    var voiceScans: [Scan]
    var records: [LearningRecord]

    var id: Date { day }
    var words: [VocabWord] { Self.unique(places.flatMap(\.words) + voiceScans.flatMap(\.words) + records.flatMap(\.words)) }
    var photoCount: Int { places.reduce(0) { $0 + $1.scans.count } }

    init(day: Date, scans: [Scan], records: [LearningRecord]) {
        self.day = day
        self.records = records.sorted { $0.createdAt < $1.createdAt }
        let sorted = scans.sorted { $0.createdAt < $1.createdAt }
        voiceScans = sorted.filter(\.isVoice)
        places = Self.places(of: sorted.filter { !$0.isVoice })
    }

    /// 同一家店（或同一个场景名）的照片并成一个地点，按第一张的时间从早到晚
    static func places(of scans: [Scan]) -> [DayPlace] {
        var order: [String] = []
        var groups: [String: [Scan]] = [:]
        for scan in scans {
            let shop = scan.placeName.trimmingCharacters(in: .whitespaces)
            let key = (shop.isEmpty ? scan.displayTitle : shop).lowercased()
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(scan)
        }
        return order.map { key in
            let group = groups[key] ?? []
            let shop = group.first?.placeName.trimmingCharacters(in: .whitespaces) ?? ""
            return DayPlace(id: key, title: shop.isEmpty ? (group.first?.displayTitle ?? "") : shop, scans: group)
        }
    }

    static func unique(_ words: [VocabWord]) -> [VocabWord] {
        var seen = Set<UUID>()
        return words.sorted { $0.addedAt < $1.addedAt }.filter { seen.insert($0.id).inserted }
    }

    /// 全部日子，新的在前
    static func all(scans: [Scan], records: [LearningRecord], calendar: Calendar = .current) -> [PickleDay] {
        HomeDates.groupByDay(TimelineEntry.merged(scans: scans, records: records), calendar: calendar) { $0.date }
            .map { group in
                var scans: [Scan] = [], records: [LearningRecord] = []
                for item in group.items {
                    switch item {
                    case .photo(let scan): scans.append(scan)
                    case .text(let record): records.append(record)
                    }
                }
                return PickleDay(day: group.day, scans: scans, records: records)
            }
    }

    // MARK: 文案

    /// 星期一 **21**
    var title: String {
        "\(HomeDates.fullWeekday(for: day)) **\(Calendar.current.component(.day, from: day))**"
    }

    /// 3 个地点 · 11 个词
    var summary: String {
        var parts: [String] = []
        if !places.isEmpty { parts.append(String(localized: "\(places.count) 个地点")) }
        parts.append(String(localized: "\(words.count) 个词"))
        return parts.joined(separator: " · ")
    }
}

extension HomeDates {
    /// 星期一 / Monday / 月曜日
    static func fullWeekday(for date: Date, locale: Locale = .current) -> String {
        date.formatted(Date.FormatStyle(locale: locale).weekday(.wide))
    }
}

// MARK: - 分段

private struct TimelineSection: Identifiable {
    enum Kind: Hashable {
        case thisWeek, lastWeek
        case month(Date)
    }

    var kind: Kind
    var days: [PickleDay]
    var id: Kind { kind }

    var title: String {
        switch kind {
        case .thisWeek: String(localized: "这**周**", comment: "Section title: this week. The part inside ** ** is italic")
        case .lastWeek: String(localized: "上**周**", comment: "Section title: last week. The part inside ** ** is italic")
        case .month(let date): "**\(HomeDates.monthName(for: date))**"
        }
    }

    static func make(_ days: [PickleDay], now: Date = Date(), calendar: Calendar = .current) -> [TimelineSection] {
        let lastWeek = calendar.date(byAdding: .weekOfYear, value: -1, to: now) ?? now
        var result: [TimelineSection] = []
        for day in days {
            let kind: Kind
            if calendar.isDate(day.day, equalTo: now, toGranularity: .weekOfYear) {
                kind = .thisWeek
            } else if calendar.isDate(day.day, equalTo: lastWeek, toGranularity: .weekOfYear) {
                kind = .lastWeek
            } else {
                kind = .month(calendar.dateInterval(of: .month, for: day.day)?.start ?? day.day)
            }
            if result.last?.kind == kind {
                result[result.count - 1].days.append(day)
            } else {
                result.append(TimelineSection(kind: kind, days: [day]))
            }
        }
        // 这周只有今天也留着标题：从这里进「这周」那一页
        if result.first?.kind != .thisWeek {
            result.insert(TimelineSection(kind: .thisWeek, days: []), at: 0)
        }
        return result
    }
}

// MARK: - 视图

struct DayTimeline: View {
    /// 最上面布袋里已经放了的那一天不再重复
    var days: [PickleDay]
    var showsWeekLink: Bool
    var zoom: Namespace.ID

    @Environment(\.pickle) private var pickle

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(TimelineSection.make(days)) { section in
                if !section.days.isEmpty || (section.kind == .thisWeek && showsWeekLink) {
                    heading(section)
                        .padding(.top, section.kind == .thisWeek ? 18 : 54)
                    ForEach(section.days) { day in
                        DayBlock(day: day, zoom: zoom)
                            .padding(.top, day.id == section.days.first?.id ? 20 : 36)
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 36)
    }

    @ViewBuilder
    private func heading(_ section: TimelineSection) -> some View {
        let title = PickleTitle(text: section.title, style: .serif, size: 29)
            .foregroundStyle(pickle.ink)
        if section.kind == .thisWeek {
            NavigationLink(value: HomeRoute.week) {
                HStack {
                    title
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(pickle.line)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            title
        }
    }
}

/// 一天
private struct DayBlock: View {
    var day: PickleDay
    var zoom: Namespace.ID
    @Environment(\.pickle) private var pickle

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink(value: HomeRoute.day(day.day)) {
                HStack(alignment: .firstTextBaseline) {
                    PickleTitle(text: day.title, size: 21)
                        .foregroundStyle(pickle.ink)
                    Spacer(minLength: 8)
                    Text(day.summary)
                        .font(.subheadline)
                        .foregroundStyle(pickle.muted)
                        .lineLimit(1)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if !day.places.isEmpty { photos }

            ForEach(day.voiceScans) { scan in
                NavigationLink(value: scan) {
                    RecordSlip(title: scan.displayTitle, symbol: nil, time: scan.createdAt)
                }
                .buttonStyle(.plain)
            }
            ForEach(day.records) { record in
                NavigationLink { RecordDetailView(record: record) } label: {
                    RecordSlip(title: record.slipTitle, symbol: record.slipSymbol, time: record.createdAt)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var photos: some View {
        if day.places.count == 1, let place = day.places.first {
            // 只去了一个地方：把那里的几张照片都摆出来
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 9) {
                    ForEach(place.scans.prefix(3)) { scan in
                        NavigationLink(value: scan) {
                            PhotoTile(scan: scan, height: place.scans.count == 1 ? 168 : 118)
                                .matchedTransitionSource(id: scan.id, in: zoom)
                        }
                        .buttonStyle(.pressable)
                        .sceneContextMenu(scan)
                        .accessibilityLabel(scan.displayTitle)
                    }
                }
                PlaceCaption(place: place)
            }
        } else {
            let columns = day.places.count == 2 || day.places.count == 4 ? 2 : 3
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9, alignment: .top), count: columns), alignment: .leading, spacing: 16) {
                ForEach(day.places) { place in
                    if let scan = place.scans.first {
                        tile(place, scan: scan)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ place: DayPlace, scan: Scan) -> some View {
        let label = VStack(alignment: .leading, spacing: 9) {
            PhotoTile(scan: scan, height: 118, count: place.scans.count)
                .matchedTransitionSource(id: scan.id, in: zoom)
            PlaceCaption(place: place)
        }
        .contentShape(.rect)

        if place.scans.count == 1 {
            NavigationLink(value: scan) { label }
                .buttonStyle(.pressable)
                .sceneContextMenu(scan)
        } else {
            NavigationLink(value: HomeRoute.day(day.day)) { label }
                .buttonStyle(.pressable)
        }
    }
}

/// 一张照片；右下角的数字是在那里拍了几张
struct PhotoTile: View {
    var scan: Scan
    var height: CGFloat
    var count = 1
    @Environment(\.pickle) private var pickle

    var body: some View {
        ScanThumbnail(scan: scan)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .clipShape(.rect(cornerRadius: 13, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                if count > 1 {
                    Text(count, format: .number)
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(pickle.ink)
                        .padding(.horizontal, 7)
                        .frame(minWidth: 25, minHeight: 25)
                        .background(pickle.paper, in: .capsule)
                        .padding(7)
                        .accessibilityLabel("\(count) 张照片")
                }
            }
    }
}

private struct PlaceCaption: View {
    var place: DayPlace
    @Environment(\.pickle) private var pickle

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(place.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(pickle.ink)
                .lineLimit(1)
            Text(place.time, style: .time)
                .font(.subheadline)
                .foregroundStyle(pickle.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// 没有照片的记录：和「怎么说」那一页同一个颜色的一条
struct RecordSlip: View {
    var title: String
    /// nil = 画一张侧脸（说出来的）
    var symbol: String?
    var time: Date
    @Environment(\.pickle) private var pickle

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                } else {
                    PickleDrawing(name: "PickleFace").frame(height: 38)
                }
            }
            .foregroundStyle(pickle.line)
            .frame(width: 24)
            Text(title)
                .font(PickleFont.italic(for: title, size: 21))
                .foregroundStyle(pickle.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            Text(time, style: .time)
                .font(.subheadline)
                .foregroundStyle(pickle.muted)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .background(pickle.block, in: .rect(cornerRadius: 18, style: .continuous))
        .contentShape(.rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

extension LearningRecord {
    /// 怎么说：显示答案（英文），不是当时问的那句话
    var slipTitle: String {
        guard kind != "import", !words.isEmpty else { return title }
        return words.prefix(3).map(\.word).joined(separator: ", ")
    }

    var slipSymbol: String? {
        switch kind {
        case "import": "books.vertical"
        case "lookup": "magnifyingglass"
        default: nil
        }
    }
}
