//
//  CircleStep.swift
//  SnapLingo
//
//  不讲解、不考试，直接用一次：一张面包店的照片，圈出不认识的词，它们就进了袋子。
//  圈完就学会了怎么用，也顺便知道从哪个水平开始（LevelService.firstLevel），词库里已经有了第一批词。
//

import SwiftUI
import SwiftData
import UIKit

struct CircleStep: View {
    @Bindable var settings: UserSettings
    /// true = 去拍第一张照片，false = 先看看首页
    var onDone: (_ takePhoto: Bool) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.pickle) private var pickle
    @State private var draft: WordLibrary.ScanDraft?
    /// 圈出来的词，按圈的先后
    @State private var circled: [String] = []
    @State private var saved = false
    @State private var failed = false

    var body: some View {
        ZStack {
            if saved {
                BaggedPage(words: circled, onDone: onDone)
                    .transition(.opacity)
            } else {
                picking
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: saved)
        .navigationBarBackButtonHidden(saved)
        .sensoryFeedback(.impact(weight: .light), trigger: circled)
        .alert("保存失败，请重试", isPresented: $failed) {
            Button("好", role: .cancel) {}
        }
        .task {
            if draft == nil { draft = SampleScene.firstTry(language: settings.nativeLanguage) }
            #if DEBUG
            // 截图用
            let step = OnboardingDebug.value(after: "-onboardingStep")
            if step == "circled" || step == "bagged" { circled = ["sourdough", "almond", "glaze"] }
            if step == "bagged" { saved = true }
            #endif
        }
    }

    // MARK: - 圈词

    private var picking: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: -8) {
                    PickleTitle(text: String(localized: "circle.title.first", defaultValue: "圈出你", comment: "First line of the title \"Circle what / you don't know\" on a welcome page"), size: 38)
                    PickleTitle(text: String(localized: "circle.title.second", defaultValue: "**不认识的词**", comment: "Second line of the title \"Circle what / you don't know\" on a welcome page. Handwritten, keep the ** **"), size: 38)
                }
                .foregroundStyle(pickle.ink)
                .accessibilityElement(children: .combine)

                if let draft {
                    CirclePhoto(image: draft.image, tokens: draft.ocr.tokens, circled: circled, onTap: toggle)
                        .padding(.top, 12)

                    FlowLayout(spacing: 9) {
                        ForEach(draft.ocr.tokens) { token in
                            SlipChip(text: token.text, isOn: circled.contains(token.text)) { toggle(token.text) }
                        }
                    }
                    .padding(.top, 16)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .pickleBottomBar(over: pickle.paper) {
            VStack(spacing: 2) {
                PickleBottomButton(title: buttonTitle, action: save)
                    .disabled(circled.isEmpty)
                Button(action: save) {
                    Text("这些我都认识", comment: "Text button on the welcome page where the user circles unknown words: I know all of these words")
                        .font(.headline)
                        .foregroundStyle(pickle.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                // 圈了词就不用这个按钮了；留着位置，页面不会跳
                .opacity(circled.isEmpty ? 1 : 0)
                .disabled(!circled.isEmpty)
            }
        }
    }

    private var buttonTitle: String {
        switch circled.count {
        case 0, 1: String(localized: "circle.save.one", defaultValue: "收进袋子", comment: "Button on the welcome page: put the circled word in the bag")
        default: String(localized: "circle.save.many", defaultValue: "把 \(circled.count) 个收进袋子", comment: "Button on the welcome page: put the N circled words in the bag")
        }
    }

    private func toggle(_ word: String) {
        withAnimation(.snappy(duration: 0.25)) {
            if let index = circled.firstIndex(of: word) { circled.remove(at: index) } else { circled.append(word) }
        }
    }

    private func save() {
        guard let draft, let extraction = draft.extraction else { return }
        let levels = Dictionary(uniqueKeysWithValues: extraction.candidates.compactMap { candidate in candidate.cefr.map { (candidate.word, $0) } })
        settings.levelScore = LevelService.firstLevel(circled: circled.compactMap { levels[$0] }, shown: Array(levels.values)).midScore
        guard !circled.isEmpty else {
            try? context.save()
            onDone(false)
            return
        }
        do {
            // 单独的写入上下文：存失败了可以重试，不会留下半张照片
            _ = try WordLibrary.saveNewScan(draft: draft, title: extraction.title, scene: extraction.scene, candidates: extraction.candidates,
                                            selectedKeys: Set(extraction.candidates.filter { circled.contains($0.word) }.map(\.key)),
                                            context: ModelContext(context.container))
            try? context.save()
            saved = true
        } catch {
            failed = true
        }
    }
}

/// 裁到有字的那一块；点哪里就圈离手指最近的那个词
private struct CirclePhoto: View {
    var image: UIImage
    var tokens: [OCRToken]
    var circled: [String]
    var onTap: (String) -> Void

    @Environment(\.pickle) private var pickle

    /// 照片上显示的那一块（占整张照片的比例）
    private static let region = CGRect(x: 0.43, y: 0.235, width: 0.565, height: 0.55)

    var body: some View {
        Color.clear
            .aspectRatio(Self.region.width * image.size.width / (Self.region.height * image.size.height), contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let size = proxy.size
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: size.width / Self.region.width, height: size.height / Self.region.height)
                        .offset(x: -Self.region.minX * size.width / Self.region.width, y: -Self.region.minY * size.height / Self.region.height)

                    ForEach(tokens) { token in
                        let rect = Self.place(token.rect, in: size)
                        if circled.contains(token.text) {
                            WordRing(lineWidth: 2.6, onPhoto: true)
                                .frame(width: rect.width + 26, height: rect.height + 18)
                                .position(x: rect.midX, y: rect.midY)
                        } else {
                            Capsule()
                                .fill(pickle.accent)
                                .frame(width: rect.width, height: 2.5)
                                .position(x: rect.midX, y: rect.maxY + 2)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .clipShape(.rect(cornerRadius: 22, style: .continuous))
            .contentShape(.rect)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { shownSize = $0 }
            .onTapGesture { point in
                let nearest = tokens.min { distance(from: point, to: $0) < distance(from: point, to: $1) }
                guard let nearest, distance(from: point, to: nearest) < 44 else { return }
                onTap(nearest.text)
            }
            // 读屏用下面那排纸条选词
            .accessibilityHidden(true)
    }

    @State private var shownSize: CGSize = .zero

    private func distance(from point: CGPoint, to token: OCRToken) -> CGFloat {
        let rect = Self.place(token.rect, in: shownSize)
        return hypot(max(rect.minX - point.x, 0, point.x - rect.maxX), max(rect.minY - point.y, 0, point.y - rect.maxY))
    }

    /// 词在整张照片上的位置 → 在裁出来这一块里的位置
    private static func place(_ rect: CGRect, in size: CGSize) -> CGRect {
        CGRect(
            x: (rect.minX - region.minX) / region.width * size.width,
            y: (rect.minY - region.minY) / region.height * size.height,
            width: rect.width / region.width * size.width,
            height: rect.height / region.height * size.height
        )
    }
}

/// 一张小纸条，点一下选中
private struct SlipChip: View {
    var text: String
    var isOn: Bool
    var action: () -> Void
    @Environment(\.pickle) private var pickle

    var body: some View {
        Button(action: action) {
            Text(verbatim: text)
                .font(.wordBody)
                .foregroundStyle(isOn ? pickle.onAccent : pickle.ink)
                .padding(.horizontal, 15)
                .frame(minHeight: 44)
                .background {
                    SlipShape().fill(isOn ? pickle.accent : pickle.card)
                    SlipShape().stroke(isOn ? pickle.line : pickle.muted.opacity(0.35), style: StrokeStyle(lineWidth: isOn ? 1.8 : 1.2, lineJoin: .round))
                }
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// 圈完了：词收进袋子，下一步去拍自己的照片
private struct BaggedPage: View {
    var words: [String]
    var onDone: (Bool) -> Void

    @Environment(\.pickle) private var pickle
    @State private var out = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PickleTitle(text: title, style: .serif)
                    .foregroundStyle(pickle.ink)
                    .padding(.horizontal, 24)
                SlipsBag(words: words, out: out)
                    .padding(.top, 22)
                Text("circle.done", tableName: nil, comment: "Text after the user circled their first words on a welcome page")
                    .font(.title3)
                    .lineSpacing(5)
                    .foregroundStyle(pickle.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 24)
                    .padding(.top, 28)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .pickleBottomBar(over: pickle.paper) {
            VStack(spacing: 2) {
                PickleBottomButton(title: String(localized: "circle.camera", defaultValue: "去拍第一张", comment: "Last page of the welcome flow: open the camera to take the first photo")) { onDone(true) }
                Button { onDone(false) } label: {
                    Text("先看看", comment: "Last page of the welcome flow: look around the app first instead of taking a photo")
                        .font(.headline)
                        .foregroundStyle(pickle.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .sensoryFeedback(.success, trigger: out)
        .onAppear { out = true }
    }

    private var title: String {
        words.count == 1
            ? String(localized: "complete.title.one", defaultValue: "**一个词**，收好了", comment: "Title of the page after a study round of exactly one word. The part inside ** ** is italic")
            : String(localized: "complete.title.many", defaultValue: "**\(words.count) 个词**，收好了", comment: "Title of the page after a study round, like \"8 words, in the bag.\". The part inside ** ** is italic")
    }
}
