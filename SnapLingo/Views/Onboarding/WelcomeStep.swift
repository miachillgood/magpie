//
//  WelcomeStep.swift
//  SnapLingo
//
//  第一次打开：两层架子，摆着身边的东西，下面写着它们的英文。
//  出场顺序：东西一件件放上架子（手机跟着轻轻震）→ 英文写上去。
//

import SwiftUI

struct WelcomeStep: View {
    var onContinue: () -> Void

    @Environment(\.pickle) private var pickle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 已经放好几件
    @State private var placed = 0
    @State private var labelled = false

    /// 设计稿（390pt 宽）里每件东西的大小
    private struct Thing {
        var drawing: String
        var width, height: CGFloat
        var word: String
    }

    private static let shelves = [
        [
            Thing(drawing: "PickleMug", width: 82, height: 82, word: "flat white"),
            Thing(drawing: "PickleMilk", width: 64, height: 107, word: "oat milk"),
            Thing(drawing: "PickleLamp", width: 92, height: 122, word: "lampshade")
        ],
        [
            Thing(drawing: "PickleShoe", width: 92, height: 74, word: "laces"),
            Thing(drawing: "PickleKey", width: 72, height: 64, word: "spare key"),
            Thing(drawing: "PickleGlasses", width: 94, height: 61, word: "lens")
        ]
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PickleLogo(size: 62)
                .padding(.leading, 22)
                .padding(.top, 12)

            GeometryReader { proxy in
                // 屏幕矮的手机整张缩小，不裁掉
                let k = min(proxy.size.width / 390, proxy.size.height / 400)
                VStack(spacing: 26 * k) {
                    ForEach(Self.shelves.indices, id: \.self) { index in
                        shelf(index, k: k)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityHidden(true)

            PickleTitle(text: String(localized: "welcome.title", defaultValue: "走到哪，**捡到哪**", comment: "Tagline on the first welcome page. The part inside ** ** is handwritten"), size: 31)
                .foregroundStyle(pickle.ink)
                .padding(.horizontal, 24)
                .padding(.bottom, 14)
        }
        .pickleBottomBar(over: pickle.paper) {
            VStack(spacing: 12) {
                PickleBottomButton(title: String(localized: "开始"), action: onContinue)
                Text("不用注册", comment: "Small note under the welcome page's Get started button")
                    .font(.footnote)
                    .foregroundStyle(pickle.muted)
            }
            .padding(.bottom, 4)
        }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: placed)
        .task { await play() }
    }

    private func shelf(_ row: Int, k: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Self.shelves[row].indices, id: \.self) { column in
                    let thing = Self.shelves[row][column]
                    let isPlaced = row * 3 + column < placed || reduceMotion
                    PickleDrawing(name: thing.drawing)
                        .foregroundStyle(pickle.line)
                        .frame(width: thing.width * k, height: thing.height * k)
                        .offset(y: isPlaced ? 3 * k : -26 * k)
                        .opacity(isPlaced ? 1 : 0)
                        .animation(.spring(response: 0.4, dampingFraction: 0.62), value: isPlaced)
                        .frame(maxWidth: .infinity, minHeight: 74 * k, alignment: .bottom)
                }
            }
            ShelfLine()
                .stroke(pickle.line, style: StrokeStyle(lineWidth: 2 * k, lineCap: .round))
                .frame(height: 5 * k)
            HStack(spacing: 0) {
                ForEach(Self.shelves[row].indices, id: \.self) { column in
                    let isMarked = row == 0 && column == 0
                    let word = Self.shelves[row][column].word
                    Text(verbatim: word)
                        .font(PickleFont.handwriting(for: word, size: 31 * k))
                        .kerning(-0.7)
                        .foregroundStyle(isMarked ? pickle.onAccent : pickle.ink)
                        .fixedSize()
                        .marked(isMarked, color: pickle.accent)
                        .opacity(labelled || reduceMotion ? 1 : 0)
                        .animation(.easeOut(duration: 0.35).delay(0.06 * Double(row * 3 + column)), value: labelled)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 9 * k)
        }
        .padding(.horizontal, 16 * k)
        .frame(width: 390 * k)
    }

    private func play() async {
        guard placed == 0, !reduceMotion else { return }
        try? await Task.sleep(for: .milliseconds(350))
        for index in 1...6 {
            placed = index
            try? await Task.sleep(for: .milliseconds(130))
        }
        try? await Task.sleep(for: .milliseconds(200))
        labelled = true
    }
}

/// 手画的一条架子线，有一点不平
private struct ShelfLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + 1))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.midY),
            control1: CGPoint(x: rect.minX + rect.width * 0.35, y: rect.minY - 1),
            control2: CGPoint(x: rect.minX + rect.width * 0.66, y: rect.maxY + 1.5)
        )
        return path
    }
}
