//
//  PickleDrawings.swift
//  SnapLingo
//
//  手绘的东西：布袋、侧脸、马克笔、圈单词的圈、单词纸条、字标。小组件也用这个文件。
//  线稿都是矢量图（Assets 里的 Pickle 文件夹），颜色跟着主题走，换用户、换照片都不用重新画。
//

import SwiftUI

/// 一张单色线稿
struct PickleDrawing: View {
    var name: String

    var body: some View {
        Image(name)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

// MARK: - 布袋

/// 倒在桌上的布袋。底色和页面一样，盖住照片的一角，看起来像照片从袋子里滑出来
struct PickleBag: View {
    @Environment(\.pickle) private var pickle

    var body: some View {
        ZStack {
            PickleDrawing(name: "PickleBagFill").foregroundStyle(pickle.paper)
            PickleDrawing(name: "PickleBagLine").foregroundStyle(pickle.line)
        }
        .aspectRatio(250.0 / 230.0, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

// MARK: - 侧脸和声音

/// 一张侧脸，嘴边是一条声音的线。说话的时候线会跟着动
struct PickleVoice: View {
    var speaking = false
    @Environment(\.pickle) private var pickle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            PickleDrawing(name: "PickleVoiceFace")
            if speaking && !reduceMotion {
                PhaseAnimator([0.62, 1.25, 0.8, 1.1]) { height in
                    line.scaleEffect(x: 1, y: height, anchor: UnitPoint(x: 0.5, y: 0.6))
                } animation: { _ in .easeInOut(duration: 0.24) }
            } else {
                line
            }
        }
        .foregroundStyle(pickle.line)
        .aspectRatio(392.0 / 185.0, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private var line: some View { PickleDrawing(name: "PickleVoiceLine") }
}

// MARK: - 马克笔

/// 马克笔划过的一块颜色，边缘不齐
struct MarkerShape: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        path.move(to: p(0.008, 0.10))
        path.addLine(to: p(0.34, 0.055))
        path.addLine(to: p(0.66, 0.045))
        path.addLine(to: p(0.967, 0))
        path.addLine(to: p(0.992, 0.825))
        path.addLine(to: p(0.917, 0.925))
        path.addLine(to: p(0.5, 0.94))
        path.addLine(to: p(0.025, 1))
        path.closeSubpath()
        return path
    }
}

extension View {
    /// 选中的那一个：后面垫一块马克笔
    @ViewBuilder
    func marked(_ isOn: Bool, color: Color, in namespace: Namespace.ID? = nil) -> some View {
        background {
            if isOn {
                if let namespace {
                    MarkerShape().fill(color)
                        .matchedGeometryEffect(id: "marker", in: namespace)
                        .padding(.horizontal, -9)
                        .padding(.vertical, -3)
                } else {
                    MarkerShape().fill(color)
                        .padding(.horizontal, -9)
                        .padding(.vertical, -3)
                }
            }
        }
    }
}

// MARK: - 圈

/// 用笔在照片上圈单词：绕两圈，出现时一笔画出来
struct WordRing: View {
    var animated = true
    var lineWidth: CGFloat = 3.2
    /// 画在照片上时垫一圈浅色的边：深色的招牌上也看得清，换哪个主题色都一样
    var onPhoto = false
    @Environment(\.pickle) private var pickle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    var body: some View {
        ZStack {
            if onPhoto {
                stroke(pickle.paper, width: lineWidth + min(3, lineWidth))
                stroke(pickle.line, width: lineWidth)
            } else {
                stroke(pickle.line, width: lineWidth)
            }
        }
        .animation(.easeOut(duration: 0.7).delay(0.25), value: drawn)
        .onAppear { drawn = true }
        .accessibilityHidden(true)
    }

    private func stroke(_ color: Color, width: CGFloat) -> some View {
        RingShape()
            .trim(from: 0, to: drawn || !animated || reduceMotion ? 1 : 0)
            .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

struct RingShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let turns = 2.05
        let steps = 90
        for step in 0...steps {
            let t = Double(step) / Double(steps)
            let angle = -2.2 + t * turns * 2 * .pi
            // 第二圈稍微错开一点，像手画的
            let drift = 1 - 0.07 * t + 0.03 * sin(angle * 2.3)
            let point = CGPoint(
                x: rect.midX + CGFloat(cos(angle) * drift) * rect.width / 2 + CGFloat(t) * 3,
                y: rect.midY + CGFloat(sin(angle) * drift) * rect.height / 2
            )
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

// MARK: - 单词纸条

/// 布袋里掉出来的一张单词纸条。复习时把单词遮住，纸条上先写问号
struct WordSlipBag: View {
    /// nil = 先不给看
    var word: String?
    var appeared = true
    @Environment(\.pickle) private var pickle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var text: String { word ?? "?" }

    var body: some View {
        GeometryReader { proxy in
            let k = proxy.size.width / 390
            ZStack(alignment: .topLeading) {
                WordSlip(text: text, k: k)
                    .rotationEffect(.degrees(7), anchor: .leading)
                    .offset(x: (appeared || reduceMotion ? 134 : 40) * k, y: 66 * k)
                PickleBag()
                    .frame(width: 190 * k, height: 175 * k)
                    .offset(x: 14 * k, y: 2 * k)
            }
        }
        .aspectRatio(390.0 / 186.0, contentMode: .fit)
        .animation(.spring(response: 0.55, dampingFraction: 0.72), value: appeared)
        .accessibilityHidden(true)
    }

}

/// 一张写着单词的纸条
struct WordSlip: View {
    var text: String
    var k: CGFloat
    @Environment(\.pickle) private var pickle

    var body: some View {
        ZStack {
            SlipShape().fill(pickle.block)
            SlipShape().stroke(pickle.line, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            Text(verbatim: text)
                .font(PickleFont.handwriting(for: text, size: 40 * k))
                .kerning(-0.6)
                .foregroundStyle(pickle.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .padding(.leading, 34 * k)
                .padding(.trailing, 10 * k)
                .contentTransition(.opacity)
        }
        .frame(width: Self.width(of: text) * k, height: 58 * k)
    }

    static func width(of text: String) -> CGFloat {
        min(238, max(150, 76 + CGFloat(text.count) * 15))
    }
}

/// 袋子里掉出来的一叠纸条，最多三张。`tucked` 时往袋子里收，只露出一截
struct SlipsBag: View {
    var words: [String]
    var out = true
    var tucked = false
    @Environment(\.pickle) private var pickle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 设计稿（390pt 宽）里三张纸条的位置：上面那张最短，中间放得下长的
    private static let spots: [(x: CGFloat, y: CGFloat, angle: Double)] = [(188, 50, -11), (156, 92, 4), (150, 134, 18)]

    var body: some View {
        GeometryReader { proxy in
            let k = proxy.size.width / 390
            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(arranged.enumerated()), id: \.offset) { index, word in
                        let spot = Self.spots[arranged.count == 1 ? 1 : index]
                        WordSlip(text: word, k: k * 0.92)
                            .rotationEffect(.degrees(isTucked ? spot.angle * 0.4 : spot.angle), anchor: .leading)
                            // 收进去时往袋口中间靠拢，不会从袋子底下露出来
                            .offset(x: (spot.x - inset) * k, y: (isTucked ? 92 + (spot.y - 92) * 0.35 : spot.y) * k)
                            .animation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.72).delay(0.09 * Double(index)), value: inset)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                // 只露出袋口右边的部分，收进去的那一截不会从提手的空隙里透出来
                .mask(alignment: .topLeading) {
                    Rectangle()
                        .padding(.leading, 112 * k)
                        .padding(.trailing, -40 * k)
                        .padding(.vertical, -60 * k)
                }
                PickleBag()
                    .frame(width: 214 * k)
                    .offset(x: 12 * k, y: 10 * k)
            }
        }
        .aspectRatio(390.0 / 222.0, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private var isTucked: Bool { tucked && !reduceMotion }

    /// 最多三张：最短的放上面，最长的放中间
    private var arranged: [String] {
        let sorted = words.prefix(3).sorted { $0.count < $1.count }
        return sorted.count == 3 ? [sorted[0], sorted[2], sorted[1]] : sorted
    }

    private var inset: CGFloat {
        if reduceMotion { return 0 }
        return tucked ? 122 : out ? 0 : 150
    }
}

/// 每天学几个：袋子里伸出来几张纸条就是几个词。五张以内写上词，再多就只剩纸条了
struct SlipFan: View {
    var count: Int
    @Environment(\.pickle) private var pickle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let samples = ["glaze", "detour", "sourdough", "alteration", "permit"]

    var body: some View {
        GeometryReader { proxy in
            let k = proxy.size.width / 390
            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    ForEach(0..<count, id: \.self) { index in
                        slip(index, k: k)
                            .transition(reduceMotion ? .opacity : .offset(x: -90 * k).combined(with: .opacity))
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .mask(alignment: .topLeading) {
                    Rectangle().padding(.leading, 112 * k).padding(.vertical, -20 * k).padding(.trailing, -20 * k)
                }
                PickleBag()
                    .frame(width: 214 * k)
                    .offset(x: 12 * k, y: (10 + Self.drop) * k)
            }
        }
        .aspectRatio(390.0 / 264.0, contentMode: .fit)
        .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.75), value: count)
        .accessibilityHidden(true)
    }

    /// 袋子上面留出来的高度，纸条多的时候会伸到那里
    private static let drop: CGFloat = 34

    private func slip(_ index: Int, k: CGFloat) -> some View {
        let spread = min(50, 14 + Double(count) * 2.6)
        let angle = count == 1 ? 0 : -spread + 2 * spread * Double(index) / Double(count - 1)
        let radians = angle * .pi / 180
        let length = (count <= 5 ? 176 : 156) + [0, 10, -6, 14, 4, -10, 8][index % 7]
        let height = count <= 5 ? 42 : max(11, 210 / CGFloat(count))
        let showsWord = count <= 5
        return ZStack {
            SlipShape().fill(pickle.block)
            SlipShape().stroke(pickle.line, style: StrokeStyle(lineWidth: count > 12 ? 1.5 : 1.9, lineCap: .round, lineJoin: .round))
            if showsWord {
                Text(verbatim: Self.samples[index % Self.samples.count])
                    .font(.custom(PickleFont.hand, fixedSize: 27 * k))
                    .foregroundStyle(pickle.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.leading, 46 * k)
                    .padding(.trailing, 8 * k)
            }
        }
        .frame(width: CGFloat(length) * k, height: height * k)
        .rotationEffect(.degrees(angle), anchor: .leading)
        .offset(
            x: (128 + 46 * CGFloat(cos(radians))) * k,
            y: (96 + Self.drop + 34 * CGFloat(sin(radians)) - height / 2) * k
        )
        // 中间的盖在两边的上面
        .zIndex(-abs(Double(index) - Double(count - 1) / 2))
    }
}

struct SlipShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 2, y: rect.minY + 5))
        path.addLine(to: CGPoint(x: rect.maxX - 4, y: rect.minY + 2))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 5))
        path.addLine(to: CGPoint(x: rect.minX + 4, y: rect.maxY - 2))
        path.closeSubpath()
        return path
    }
}

// MARK: - Logo

/// Mia 画的那根酸黄瓜：蓝色的线、橙色的底，两层叠在一起。颜色跟着主题走，默认米色时和图标一样
struct PickleMark: View {
    @Environment(\.pickle) private var pickle

    var body: some View {
        ZStack {
            PickleDrawing(name: "PickleMarkFill").foregroundStyle(pickle.accent)
            PickleDrawing(name: "PickleMarkLine").foregroundStyle(pickle.line)
        }
        .aspectRatio(1179.0 / 1115.0, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Logo 和名字横着放在一起
struct PickleLogo: View {
    var size: CGFloat = 62
    @Environment(\.pickle) private var pickle

    var body: some View {
        HStack(spacing: size * 0.16) {
            PickleMark().frame(width: size * 1.02)
            Text(verbatim: "Pickle")
                .font(.custom(PickleFont.serifBoldItalic, fixedSize: size))
                .kerning(-size * 0.045)
                .foregroundStyle(pickle.ink)
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Pickle"))
        .accessibilityAddTraits(.isHeader)
    }
}
