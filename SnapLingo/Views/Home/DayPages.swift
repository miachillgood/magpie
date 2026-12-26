//
//  DayPages.swift
//  SnapLingo
//
//  从首页点进去的两页：某一天（一个地点一个地点往下排）、这一周（七天，拍了什么就画什么）。
//

import SwiftData
import SwiftUI

enum HomeRoute: Hashable {
    case sayIt
    case day(Date)
    case week
}

// MARK: - 某一天

struct DayPageView: View {
    var day: Date
    var zoom: Namespace.ID

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.pickle) private var pickle
    @Query(sort: \Scan.createdAt) private var allScans: [Scan]
    @Query private var allRecords: [LearningRecord]

    private var content: PickleDay {
        let calendar = Calendar.current
        return PickleDay(
            day: day,
            scans: allScans.filter { calendar.isDate($0.createdAt, inSameDayAs: day) && !$0.isSamplePhoto },
            records: allRecords.filter { calendar.isDate($0.createdAt, inSameDayAs: day) }
        )
    }

    var body: some View {
        let content = content
        let count = content.words.count
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                PickleTitle(text: content.title)
                    .foregroundStyle(pickle.ink)
                    .padding(.bottom, -14)
                ForEach(content.places) { stop($0) }
                ForEach(content.voiceScans) { scan in
                    NavigationLink(value: scan) { RecordSlip(title: scan.displayTitle, symbol: nil, time: scan.createdAt) }
                        .buttonStyle(.plain)
                }
                ForEach(content.records) { record in
                    NavigationLink { RecordDetailView(record: record) } label: {
                        RecordSlip(title: record.slipTitle, symbol: record.slipSymbol, time: record.createdAt)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(pickle.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .pickleBottomBar(over: pickle.paper) {
            if count > 0 {
                PickleBottomButton(title: String(localized: "学这 \(count) 个词")) {
                    coordinator.startStudy(.day(day))
                }
            }
        }
    }

    private func stop(_ place: DayPlace) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(place.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(pickle.ink)
                Spacer(minLength: 8)
                Text(place.time, style: .time)
                    .font(.subheadline)
                    .foregroundStyle(pickle.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            let columns = min(max(place.scans.count, 1), 3)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: columns), spacing: 9) {
                ForEach(place.scans) { scan in
                    NavigationLink(value: scan) {
                        PhotoTile(scan: scan, height: [168, 118, 92][columns - 1])
                            .matchedTransitionSource(id: scan.id, in: zoom)
                    }
                    .buttonStyle(.pressable)
                    .sceneContextMenu(scan)
                    .accessibilityLabel(scan.displayTitle)
                }
            }

            FlowLayout(spacing: 12) {
                ForEach(place.words) { word in
                    NavigationLink(value: word) {
                        Text(word.word)
                            .font(PickleFont.italic(for: word.word, size: 21))
                            .foregroundStyle(pickle.ink)
                            .frame(minHeight: 32)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - 这一周

struct WeekPageView: View {
    var zoom: Namespace.ID

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.pickle) private var pickle
    @Query(sort: \Scan.createdAt) private var allScans: [Scan]
    @Query private var allRecords: [LearningRecord]
    @State private var picked: Date?
    @Namespace private var marker

    private struct Slot: Identifiable {
        var date: Date
        var content: PickleDay?
        var id: Date { date }
    }

    private var week: DateInterval {
        Calendar.current.dateInterval(of: .weekOfYear, for: Date()) ?? DateInterval(start: Date(), duration: 7 * 86_400)
    }

    private var slots: [Slot] {
        let calendar = Calendar.current
        let week = week
        let days = PickleDay.all(
            scans: allScans.filter { week.contains($0.createdAt) && !$0.isSamplePhoto },
            records: allRecords.filter { week.contains($0.createdAt) }
        )
        return (0..<7).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: week.start) else { return nil }
            return Slot(date: date, content: days.first { calendar.isDate($0.day, inSameDayAs: date) })
        }
    }

    var body: some View {
        let slots = slots
        let active = slots.filter { $0.content != nil }
        let selected = active.first { $0.date == picked } ?? active.last
        let count = PickleDay.unique(active.compactMap(\.content).flatMap(\.words)).count

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PickleTitle(text: String(localized: "\(count) **个小发现**", comment: "Title of the weekly page: number of words picked up this week. The part inside ** ** is italic, e.g. 32 **little finds.**"), style: .serif)
                    .foregroundStyle(pickle.ink)
                    .contentTransition(.numericText())
                    .padding(.horizontal, 24)
                    .padding(.top, 12)

                table(slots, selected: selected?.date)
                    .padding(.top, 22)

                if let day = selected?.content {
                    detail(day)
                        .id(day.id)
                        .transition(.opacity)
                        .padding(.horizontal, 24)
                        .padding(.top, 20)
                } else {
                    Text("这周还没有捡到词，出去逛逛？")
                        .font(.title3)
                        .foregroundStyle(pickle.muted)
                        .padding(24)
                }
            }
            .padding(.bottom, 24)
        }
        .background(pickle.paper.ignoresSafeArea())
        .navigationTitle(rangeText)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: picked)
        .pickleBottomBar(over: pickle.paper) {
            if let day = selected?.content, !day.words.isEmpty {
                PickleBottomButton(title: String(localized: "复习\(HomeDates.fullWeekday(for: day.day))", comment: "Button: review the words of that weekday, e.g. Review Friday")) {
                    coordinator.startStudy(.day(day.day))
                }
            }
        }
    }

    private var rangeText: String {
        let end = week.end.addingTimeInterval(-1)
        return (week.start..<end).formatted(.interval.month(.abbreviated).day())
    }

    /// 一条桌面线，上面摆着每天捡到的东西；没拍的那天空着
    private func table(_ slots: [Slot], selected: Date?) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(slots) { slot in
                    Button { pick(slot) } label: {
                        ZStack(alignment: .bottom) {
                            Color.clear
                            if let scene = scene(of: slot) {
                                PickleDrawing(name: scene.drawing)
                                    .frame(width: scene.drawingSize.width, height: scene.drawingSize.height)
                                    .fixedSize()
                                    .foregroundStyle(pickle.line)
                                    .scaleEffect(slot.date == selected ? 1.08 : 1, anchor: .bottom)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 112)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(slot.content == nil)
                    .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12)
            .overlay(alignment: .bottom) {
                Capsule().fill(pickle.line)
                    .frame(height: 1.8)
                    .padding(.horizontal, 10)
                    .offset(y: 1)
            }

            HStack(spacing: 0) {
                ForEach(slots) { slot in
                    let isSelected = slot.date == selected
                    Button { pick(slot) } label: {
                        Text(slot.date, format: .dateTime.weekday(.abbreviated))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(isSelected ? pickle.onAccent : slot.content == nil ? pickle.muted.opacity(0.75) : pickle.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background {
                                if isSelected {
                                    Circle().fill(pickle.accent)
                                        .frame(width: 42, height: 42)
                                        .matchedGeometryEffect(id: "day", in: marker)
                                }
                            }
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(slot.content == nil)
                    .accessibilityLabel(Text(slot.date, format: .dateTime.weekday(.wide).day()))
                    .accessibilityValue(slot.content?.summary ?? "")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func pick(_ slot: Slot) {
        guard slot.content != nil else { return }
        withAnimation(.snappy(duration: 0.35)) { picked = slot.date }
    }

    /// 那天最主要的场景：捡到词最多的地方
    private func scene(of slot: Slot) -> SceneType? {
        guard let content = slot.content else { return nil }
        let main = (content.places.flatMap(\.scans) + content.voiceScans).max { $0.words.count < $1.words.count }
        return main?.scene ?? .general
    }

    @ViewBuilder
    private func detail(_ day: PickleDay) -> some View {
        let place = day.places.max { $0.words.count < $1.words.count }
        let words = PickleDay.unique((place?.words ?? []) ) + day.words.filter { word in !(place?.words.contains { $0.id == word.id } ?? false) }
        VStack(alignment: .leading, spacing: 0) {
            if let scan = place?.scans.first {
                NavigationLink(value: scan) {
                    ScanThumbnail(scan: scan)
                        .aspectRatio(342.0 / 262.0, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: 24, style: .continuous))
                        .matchedTransitionSource(id: scan.id, in: zoom)
                }
                .buttonStyle(.pressable)
                .sceneContextMenu(scan)
                .accessibilityLabel(scan.displayTitle)
            }
            if let word = words.first {
                NavigationLink(value: word) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(word.word)
                            .font(PickleFont.italic(for: word.word, size: 33))
                            .foregroundStyle(pickle.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Spacer(minLength: 8)
                        if let place {
                            Text(place.title)
                                .font(.subheadline)
                                .foregroundStyle(pickle.muted)
                                .lineLimit(1)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.top, 14)
            }
            if words.count > 1 {
                Text(others(Array(words.dropFirst())))
                    .font(.body)
                    .foregroundStyle(pickle.muted)
                    .padding(.top, 2)
            }
        }
    }

    /// aioli, glaze 和另外 4 个
    private func others(_ words: [VocabWord]) -> String {
        let shown = words.prefix(2).map(\.word).joined(separator: ", ")
        let rest = words.count - 2
        guard rest > 0 else { return shown }
        return String(localized: "\(shown) 和另外 \(rest) 个", comment: "After two example words: and N more, e.g. aioli, glaze and 4 more")
    }
}
