//
//  WordRow.swift
//  SnapLingo
//
//  词库、照片、文件夹里的一行单词：衬线大字、意思，右边是当时照片里的那一小块。
//

import SwiftUI

struct WordRow: View {
    var word: VocabWord
    /// 右边要不要放照片（在一张照片自己的页面里就不用了）
    var showsScene = true

    @Environment(\.pickle) private var pickle
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title) private var wordSize: CGFloat = 28
    @AppStorage(AIConsent.storageKey) private var consentRaw = AIConsent.State.undecided.rawValue

    private var meaning: String {
        if !word.meaning.isEmpty { return word.meaning }
        if word.explanationStatus == .ready { return String(localized: "暂无释义") }
        return consentRaw == AIConsent.State.granted.rawValue
            ? String(localized: "正在生成解释…") : String(localized: "AI 释义已关闭")
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: word.word)
                    .font(PickleFont.roman(for: word.word, size: wordSize))
                    .kerning(-0.8)
                    .foregroundStyle(pickle.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(verbatim: meaning)
                    .font(.subheadline)
                    .foregroundStyle(pickle.muted)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsScene {
                WordThumb(word: word)
                    .frame(width: 64, height: 52)
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(word.state.displayName)
    }
}

/// 照片里这个词的那一小块。没有照片的词（说出来的、导入的）放场景的线条图
struct WordThumb: View {
    var word: VocabWord

    @Environment(\.pickle) private var pickle
    @State private var image: UIImage?
    @MainActor private static let cache = NSCache<NSString, UIImage>()

    private var scan: Scan? { word.scans.first { !$0.isVoice } }

    var body: some View {
        ZStack {
            if let image {
                // 不撑大外面的框
                Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped()
            } else if let scan {
                ScanThumbnail(scan: scan)
            } else {
                IconImage(name: SceneType.of(word).iconName, size: 34)
                    .foregroundStyle(pickle.line)
            }
        }
        .accessibilityHidden(true)
        .task(id: word.id) { await load() }
    }

    private func load() async {
        guard let scan else { return }
        let key = "\(word.id)-\(scan.id)" as NSString
        if let cached = Self.cache.object(forKey: key) { image = cached; return }
        guard let rect = WordCrops.spots(for: scan, limit: 60).first(where: { $0.word.id == word.id })?.rect,
              let data = scan.imageData else { return }
        let crop = await Task.detached(priority: .userInitiated) {
            WordCrops.crop(imageData: data, around: rect, aspect: 64.0 / 52.0, maxPixel: 220)
        }.value
        guard let crop else { return }
        Self.cache.setObject(crop, forKey: key)
        image = crop
    }
}
