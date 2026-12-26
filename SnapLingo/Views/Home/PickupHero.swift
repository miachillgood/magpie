//
//  PickupHero.swift
//  SnapLingo
//
//  首页最上面：Today I picked up。布袋倒在桌上，照片从里面滑出来；
//  下面一排是捡到的词（选中的那个直接看到意思），再下面一个按钮。
//

import SwiftUI

struct PickupHero: View {
    var title: String
    var photos: [Scan]
    var chips: [HeroChip]
    var action: HomeHeroAction
    var actionTitle: String
    var actionSymbol: String?
    /// 按钮右边的小字：2 个地点 / 10 张照片
    var note: String?
    var zoom: Namespace.ID
    var onAction: (HomeHeroAction) -> Void
    /// 点布袋：看今天的全部照片
    var onOpenBag: () -> Void

    @Environment(\.pickle) private var pickle
    @State private var selection = 0
    @Namespace private var marker

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PickleTitle(text: title)
                .foregroundStyle(pickle.ink)
                .padding(.horizontal, 24)
                .padding(.top, 2)
                .padding(.bottom, -14)

            BagPile(photos: ordered, zoom: zoom, onOpen: { onAction(.openScan($0)) }, onOpenBag: onOpenBag)
                .padding(.top, 8)

            ViewThatFits(in: .horizontal) {
                ForEach(Array(stride(from: min(chips.count, 3), through: 1, by: -1)), id: \.self) { count in
                    chipRow(count)
                }
            }
            .padding(.top, 6)

            // 字号调得很大时一行放不下，按钮和小字各占一行
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    pill.fixedSize()
                    Spacer(minLength: 0)
                    noteText.fixedSize()
                }
                VStack(alignment: .leading, spacing: 10) {
                    pill
                    noteText
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var pill: some View {
        PicklePillButton(title: actionTitle, symbol: actionSymbol) { onAction(action) }
    }

    @ViewBuilder
    private var noteText: some View {
        if let note {
            Text(note)
                .font(.callout)
                .foregroundStyle(pickle.muted)
        }
    }

    /// 选中哪个词，拍到它的那张照片就翻到最上面
    private var ordered: [Scan] {
        guard chips.indices.contains(selection), case .word(let word) = chips[selection],
              let index = photos.firstIndex(where: { scan in scan.words.contains { $0.id == word.id } }) else { return photos }
        var result = photos
        result.insert(result.remove(at: index), at: 0)
        return result
    }

    // MARK: 单词

    private func chipRow(_ count: Int) -> some View {
        HStack(spacing: 22) {
            ForEach(0..<count, id: \.self) { index in
                chip(chips[index], index: index)
            }
        }
        .fixedSize(horizontal: count > 1, vertical: false)
        .padding(.leading, 33)
        .padding(.trailing, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ chip: HeroChip, index: Int) -> some View {
        let isSelected = index == min(selection, chips.count - 1)
        return Button {
            // 第一下选中、看意思，再点一下打开单词
            if isSelected { open(chip) } else {
                withAnimation(.snappy(duration: 0.3)) { selection = index }
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(chip.title)
                    .font(.title3.weight(.medium))
                if isSelected, let gloss = gloss(of: chip) {
                    Text(gloss)
                        .font(.subheadline)
                        .transition(.opacity)
                }
            }
            .lineLimit(1)
            .foregroundStyle(isSelected ? pickle.onAccent : pickle.ink)
            .marked(isSelected, color: pickle.accent, in: marker)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if case .word(let word) = chip {
                Button("查看这个词", systemImage: "text.page") { onAction(.openWord(word)) }
                Button("朗读", systemImage: "speaker.wave.2") { SpeechService.shared.speak(word.word) }
            }
        }
        .accessibilityLabel([chip.title, gloss(of: chip) ?? ""].joined(separator: " "))
        .accessibilityAction { open(chip) }
    }

    private func gloss(of chip: HeroChip) -> String? {
        if case .word(let word) = chip { HomeView.shortGloss(word.gloss) } else { nil }
    }

    private func open(_ chip: HeroChip) {
        switch chip {
        case .word(let word): onAction(.openWord(word))
        case .sample(let sample): onAction(.openSample(sample))
        case .text: break
        }
    }
}

// MARK: - 布袋和照片

/// 最多露出三张照片，再多也不会挤；其余的点布袋看
private struct BagPile: View {
    var photos: [Scan]
    var zoom: Namespace.ID
    var onOpen: (Scan) -> Void
    var onOpenBag: () -> Void

    @Environment(\.pickle) private var pickle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var poured = false

    /// 设计稿（390pt 宽）里每张照片的位置
    private struct Spot {
        var x, y, width, height: CGFloat
        var angle: Double
        var order: Double
    }

    private struct Placed: Identifiable {
        var scan: Scan
        var spot: Spot
        var index: Int
        var id: UUID { scan.id }
    }

    private var placed: [Placed] {
        zip(photos, spots).enumerated().map { Placed(scan: $0.element.0, spot: $0.element.1, index: $0.offset) }
    }

    private var spots: [Spot] {
        if photos.count == 1 {
            return [Spot(x: 208, y: 40, width: 164, height: 164, angle: 6, order: 1)]
        }
        return [
            Spot(x: 220, y: 29, width: 152, height: 145, angle: 7, order: 1),
            Spot(x: 158, y: 126, width: 137, height: 106, angle: -9, order: 0),
            Spot(x: 278, y: 169, width: 97, height: 78, angle: 5, order: 2)
        ]
    }

    var body: some View {
        GeometryReader { proxy in
            let k = proxy.size.width / 390
            ZStack(alignment: .topLeading) {
                ForEach(placed) { item in
                    photo(item.scan, spot: item.spot, index: item.index, k: k)
                }
                Button(action: onOpenBag) {
                    PickleBag()
                        .frame(width: (photos.isEmpty ? 295 : 272) * k)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .offset(x: (photos.isEmpty ? 22 : -2) * k, y: 8 * k)
                .zIndex(5)
                .accessibilityLabel(photos.isEmpty ? "拍张照片" : "看这一天的全部照片")
            }
        }
        .aspectRatio(390.0 / (photos.isEmpty ? 288 : 258), contentMode: .fit)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: photos.map(\.id))
        .onAppear { poured = true }
    }

    private func photo(_ scan: Scan, spot: Spot, index: Int, k: CGFloat) -> some View {
        let out = poured || reduceMotion
        return Button { onOpen(scan) } label: {
            ScanThumbnail(scan: scan)
                .frame(width: spot.width * k, height: spot.height * k)
                .clipShape(.rect(cornerRadius: 7 * k, style: .continuous))
                .matchedTransitionSource(id: scan.id, in: zoom)
        }
        .buttonStyle(.pressable)
        .sceneContextMenu(scan)
        .rotationEffect(.degrees(out ? spot.angle : spot.angle - 26))
        .scaleEffect(out ? 1 : 0.55)
        .offset(x: (out ? spot.x : 96) * k, y: (out ? spot.y : 70) * k)
        .zIndex(spot.order)
        .animation(reduceMotion ? nil : .spring(response: 0.7, dampingFraction: 0.74).delay(0.15 + 0.09 * Double(index)), value: poured)
        .accessibilityLabel(scan.displayTitle)
    }
}

// MARK: - 怎么说

/// 通往「怎么说」的门：用那一页的底色，点开时整块放大成那一页
struct SayItDoor: View {
    @Environment(\.pickle) private var pickle

    var body: some View {
        HStack(spacing: 8) {
            PickleTitle(text: String(localized: "sayit.title", defaultValue: "这个**怎么说？**", comment: "Entry on the home page to ask how to say something in English. The part inside ** ** is handwritten"), size: 24)
                .foregroundStyle(pickle.ink)
            Spacer(minLength: 0)
            Image(systemName: "arrow.right")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(pickle.ink)
        }
        .padding(.leading, 86)
        .padding(.trailing, 20)
        .padding(.top, 38)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
        .background(alignment: .topLeading) {
            PickleDrawing(name: "PickleFace")
                .foregroundStyle(pickle.line)
                .frame(width: 68, height: 119)
                .offset(x: 12, y: 6)
        }
        .background(pickle.block)
        .clipShape(.rect(cornerRadius: 28, style: .continuous))
        .contentShape(.rect(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint("说一说，或打字描述")
    }
}
