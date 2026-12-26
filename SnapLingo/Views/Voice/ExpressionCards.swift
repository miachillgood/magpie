import SwiftUI

/// Segment/rectangle intersection catches cards crossed between fast touch samples.
nonisolated enum StrokeSelection {
    static func intersects(from a: CGPoint, to b: CGPoint, rect: CGRect) -> Bool {
        var low: CGFloat = 0, high: CGFloat = 1
        for (start, delta, minimum, maximum) in [(a.x, b.x-a.x, rect.minX, rect.maxX), (a.y, b.y-a.y, rect.minY, rect.maxY)] {
            if abs(delta) < 0.0001 { if start < minimum || start > maximum { return false } }
            else {
                let t1 = (minimum-start)/delta, t2 = (maximum-start)/delta
                low = max(low, min(t1,t2)); high = min(high, max(t1,t2))
                if low > high { return false }
            }
        }
        return true
    }
}

private struct CardFrames: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) { value.merge(nextValue(), uniquingKeysWith: { _, b in b }) }
}

struct ExpressionCards: View {
    var items: [ExpressionSuggestion]
    var saved: Set<Int>
    @Binding var selected: Set<Int>
    var enabled: Bool
    /// 前几条已经在上面放大显示了，这里跳过
    var skipping = 0
    var onCollect: (Set<Int>) -> Void
    @State private var frames: [Int: CGRect] = [:]
    @State private var previous: CGPoint?
    private func crossed(by value: DragGesture.Value) -> Set<Int> {
        Set(frames.compactMap { index, frame in
            guard !saved.contains(index) else { return nil }
            let hit = StrokeSelection.intersects(from: previous ?? value.startLocation,
                                                 to: value.location, rect: frame.insetBy(dx: -12, dy: 0))
            return hit ? index : nil
        })
    }

    var body: some View {
        VStack(spacing: 12) {
            ForEach(items.indices.dropFirst(skipping), id: \.self) { index in
                HStack(alignment: .top, spacing: 8) {
                    // 从左侧选择区开始划，卡片正文留给滚动手势。
                    Image(systemName: saved.contains(index) || selected.contains(index) ? "checkmark.circle.fill" : "plus.circle")
                        .font(.title2).foregroundStyle(Theme.brand)
                        .frame(width: 44).frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .background(GeometryReader { geometry in
                            Color.clear.preference(key: CardFrames.self, value: [index: geometry.frame(in: .named("expressionCards"))])
                        })
                        .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("expressionCards"))
                            .onChanged { value in
                                guard enabled else { return }
                                selected.formUnion(crossed(by: value))
                                previous = value.location
                            }
                            .onEnded { value in
                                // 抬手的坐标也要算进去，避免快速滑过最后一张时漏选。
                                let batch = selected.union(crossed(by: value))
                                previous = nil
                                if enabled && !batch.isEmpty { onCollect(batch) }
                            })
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(items[index].phrase).font(.title3.bold())
                        Text(items[index].meaning).foregroundStyle(.secondary)
                        Text(saved.contains(index) ? String(localized: "已收下") : SceneType(key: items[index].scene).displayName)
                            .font(.caption).foregroundStyle(Theme.homeMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                    .onTapGesture { if enabled && !saved.contains(index) { onCollect([index]) } }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { if enabled && !saved.contains(index) { onCollect([index]) } }
                    .accessibilityAction(named: "收下这个词") { if enabled && !saved.contains(index) { onCollect([index]) } }
                    Button { SpeechService.shared.speak(items[index].phrase) } label: {
                        Image(systemName: "speaker.wave.2").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain).padding(.top, 6)
                    .accessibilityLabel("朗读 \(items[index].phrase)")
                }
                .foregroundStyle(Theme.ink)
                .background(selected.contains(index) || saved.contains(index) ? CollectionStyle.selected : Theme.card, in: .rect(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(selected.contains(index) ? Theme.brand : .clear, lineWidth: 2))
            }
        }
        .coordinateSpace(name: "expressionCards")
        .onPreferenceChange(CardFrames.self) { frames = $0 }
    }
}
