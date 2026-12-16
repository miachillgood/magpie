import SwiftUI

/// Prepare a clue without rendering the unmasked photo or the answer first.
struct PhotoRecall {
    let image: UIImage
    let masks: [CGRect]
    let hint: String

    init?(word: VocabWord) {
        let clue = [word.gloss, word.meaning].first {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !$0.localizedCaseInsensitiveContains(word.word)
        }
        guard let clue else { return nil }

        // If the latest encounter has no usable OCR, try the preceding photos.
        for scan in word.scans.sorted(by: { $0.createdAt > $1.createdAt }) {
            let tokens = scan.tokens
            guard !tokens.isEmpty else { continue }
            let surface = scan.candidates.first { $0.key == word.normalizedForm }?.word
            let boxes = Self.boxes(tokens: tokens, word: word.word, surface: surface)
            guard !boxes.isEmpty, let photo = scan.fullImage else { continue }
            image = photo
            masks = boxes
            hint = clue
            return
        }
        return nil
    }

    /// Keep every matching token, including repeated occurrences and multi-line phrases.
    static func boxes(tokens: [OCRToken], word: String, surface: String?) -> [CGRect] {
        guard Set(tokens.map(\.id)).count == tokens.count else { return [] }
        let matcher = TokenMatcher(tokens: tokens)
        let ids = matcher.tokenIDs(for: [word, surface].compactMap { $0 })
        let rects = tokens.filter { ids.contains($0.id) }.map(\.rect)
        let bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard rects.allSatisfy({ !$0.isEmpty && bounds.contains($0) }) else { return [] }
        return rects
    }
}

struct PhotoRecallView: View {
    let prompt: PhotoRecall

    var body: some View {
        VStack(spacing: Spacing.md) {
            Image(uiImage: prompt.image)
                .resizable()
                .scaledToFit()
                .overlay {
                    GeometryReader { proxy in
                        ForEach(prompt.masks.indices, id: \.self) { index in
                            let rect = prompt.masks[index]
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Theme.ink)
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.sparkle, lineWidth: 1.5))
                                .frame(width: rect.width * proxy.size.width + 10,
                                       height: rect.height * proxy.size.height + 8)
                                .position(x: rect.midX * proxy.size.width, y: rect.midY * proxy.size.height)
                        }
                    }
                }
                .clipShape(.rect(cornerRadius: Radius.card))
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text("遮住的是哪个英文？", tableName: "PhotoLearning")
                .font(.headline)
            Text(prompt.hint)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.75)
            Text("轻点卡片查看答案", tableName: "PhotoLearning")
                .foregroundStyle(.secondary)
                .font(.subheadline)
        }
        .padding(Spacing.md)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
