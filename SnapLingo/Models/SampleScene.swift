import UIKit

/// A bundled photo with three hand-picked regions. No camera, location, OCR or AI needed.
enum SampleScene: String, CaseIterable, Identifiable {
    case bakery, bus, street

    var id: Self { self }

    var title: String {
        switch self {
        case .bakery: String(localized: "面包店")
        case .bus: String(localized: "公交车")
        case .street: String(localized: "路牌")
        }
    }

    private struct Entry {
        let word: String
        let part: String
        let level: CEFRLevel
        let line: String
        let rect: CGRect
        let meaning: String
        let example: String
        let translation: String

        init(_ word: String, _ part: String, _ level: CEFRLevel, _ line: String,
             _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
             _ meaning: String, _ example: String, _ translation: String) {
            self.word = word
            self.part = part
            self.level = level
            self.line = line
            self.rect = CGRect(x: x, y: y, width: width, height: height)
            self.meaning = meaning
            self.example = example
            self.translation = translation
        }
    }

    func draft(language: NativeLanguage) -> WordLibrary.ScanDraft {
        let image: UIImage
        let scene: SceneType
        let entries: [Entry]
        switch self {
        case .bakery:
            image = UIImage(resource: .demoBakery)
            scene = .restaurant
            entries = [
                Entry("sourdough", "n.", .b2, "Sourdough", 0.51, 0.276, 0.13, 0.034,
                      "酸种面包", "A loaf of sourdough, please.", "请给我一条酸种面包。"),
                Entry("almond", "n.", .b1, "Almond Croissant", 0.477, 0.64, 0.057, 0.033,
                      "杏仁", "Do you have almond milk?", "有杏仁奶吗？"),
                Entry("glaze", "n.", .c1, "Vanilla glaze", 0.881, 0.74, 0.04, 0.032,
                      "糖霜", "The cake has a lemon glaze.", "蛋糕上有一层柠檬糖霜。")
            ]
        case .bus:
            image = UIImage(resource: .demoBus)
            scene = .transport
            entries = [
                Entry("outbound", "adj.", .b2, "Outbound", 0.831, 0.10, 0.096, 0.039,
                      "开往城外的", "Is this the outbound bus?", "这是开往城外的公交车吗？"),
                Entry("transfer", "v.", .b1, "Transfer", 0.834, 0.182, 0.084, 0.036,
                      "换乘", "Transfer here for the airport.", "去机场请在这里换乘。"),
                Entry("disruption", "n.", .b2, "Service disruption", 0.68, 0.453, 0.097, 0.031,
                      "服务中断", "Expect some disruption this weekend.", "本周末部分服务可能中断。")
            ]
        case .street:
            image = UIImage(resource: .demoStreet)
            scene = .signage
            entries = [
                Entry("pedestrian", "n.", .b1, "Pedestrian", 0.5, 0.15, 0.114, 0.031,
                      "行人", "A pedestrian is crossing the road.", "一名行人正在过马路。"),
                Entry("permit", "n.", .b2, "Permit holders only", 0.537, 0.434, 0.066, 0.028,
                      "许可证", "Do I need a parking permit?", "我需要停车许可证吗？"),
                Entry("detour", "n.", .b2, "Detour", 0.72, 0.628, 0.20, 0.06,
                      "绕行路线", "Follow the detour past the shops.", "沿绕行路线经过商店。")
            ]
        }
        return Self.draft(image: image, scene: scene, title: title, entries: entries, language: language)
    }

    /// 欢迎页里圈词用的照片：面包店，七个词从容易到难，圈了哪些顺便能看出水平
    static func firstTry(language: NativeLanguage) -> WordLibrary.ScanDraft {
        draft(image: UIImage(resource: .demoBakery), scene: .restaurant, title: SampleScene.bakery.title, entries: [
            Entry("sourdough", "n.", .b2, "Sourdough", 0.51, 0.276, 0.13, 0.034,
                  "酸种面包", "A loaf of sourdough, please.", "请给我一条酸种面包。"),
            Entry("almond", "n.", .b1, "Almond Croissant", 0.477, 0.64, 0.057, 0.033,
                  "杏仁", "Do you have almond milk?", "有杏仁奶吗？"),
            Entry("glaze", "n.", .c1, "Vanilla glaze", 0.881, 0.74, 0.04, 0.032,
                  "糖霜", "The cake has a lemon glaze.", "蛋糕上有一层柠檬糖霜。"),
            Entry("leavened", "adj.", .c2, "Naturally leavened", 0.576, 0.318, 0.064, 0.024,
                  "发酵过的", "Is this bread leavened?", "这个面包是发酵过的吗？"),
            Entry("savoury", "adj.", .b2, "Savoury and flaky", 0.741, 0.2865, 0.038, 0.02,
                  "咸味的", "Do you have anything savoury?", "有咸的吗？"),
            Entry("seasonal", "adj.", .b1, "Seasonal Muffin", 0.7335, 0.3875, 0.055, 0.02,
                  "当季的", "What's the seasonal muffin today?", "今天的当季玛芬是什么口味？"),
            Entry("blueberry", "n.", .a2, "Blueberry Danish", 0.819, 0.694, 0.084, 0.034,
                  "蓝莓", "One blueberry muffin, please.", "请给我一个蓝莓玛芬。")
        ], language: language)
    }

    private static func draft(image: UIImage, scene: SceneType, title: String, entries: [Entry], language: NativeLanguage) -> WordLibrary.ScanDraft {
        // Learning content follows the learner's language, independently of the interface.
        let bundle = Bundle.main.path(forResource: language.rawValue, ofType: "lproj")
            .flatMap(Bundle.init(path:)) ?? .main
        func localized(_ key: String) -> String {
            bundle.localizedString(forKey: key, value: nil, table: nil)
        }
        let lines = entries.map { OCRLine(text: $0.line, rect: $0.rect) }
        let tokens = entries.enumerated().map { index, entry in
            OCRToken(id: index, text: entry.word, rect: entry.rect, lineIndex: index)
        }
        let candidates = entries.map { entry in
            WordCandidate(word: entry.word, lemma: entry.word, partOfSpeech: entry.part,
                          cefrRaw: entry.level.rawValue, gloss: localized(entry.meaning),
                          sampleExample: entry.example,
                          sampleTranslation: language == .english ? nil : localized(entry.translation))
        }
        return WordLibrary.ScanDraft(
            image: image,
            ocr: OCRResult(fullText: lines.map(\.text).joined(separator: "\n"), lines: lines, tokens: tokens),
            extraction: SceneExtraction(scene: scene, title: title, candidates: candidates)
        )
    }
}
