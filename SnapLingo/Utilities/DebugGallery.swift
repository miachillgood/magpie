//
//  DebugGallery.swift
//  SnapLingo
//
//  只在调试时用：-screen widgets 把小组件按真实大小摆在一页上看
//

#if DEBUG
import SwiftUI

struct DebugGallery: View {
    static var wanted: Bool { ProcessInfo.processInfo.arguments.contains("widgets") }

    @AppStorage(HomeTheme.storageKey) private var themeRaw = HomeTheme.standard.rawValue
    @Environment(\.pickle) private var pickle

    private let card = WatchCard(id: UUID(), word: "sourdough", phonetic: "", meaning: String(localized: "酸种面包"),
                                 example: "I'd like a loaf of sourdough, please.", exampleTranslation: "", isNew: false)

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                HStack(spacing: 22) {
                    tile(170, 170) { WordWidgetSmall(card: card) }
                    tile(170, 170) { WordWidgetSmall(card: nil) }
                }
                tile(364, 170) { WordWidgetMedium(card: card) }
                tile(364, 170) { ReviewWidgetMedium(card: card, revealed: false, remaining: 8) }
                tile(364, 170) { ReviewWidgetMedium(card: card, revealed: true, remaining: 8) }
                tile(364, 170) { ReviewWidgetMedium(card: nil, revealed: false, remaining: 0) }
            }
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGray4))
    }

    private func tile(_ width: CGFloat, _ height: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(16)
            .frame(width: width, height: height)
            .background(pickle.paper)
            .clipShape(.rect(cornerRadius: 26, style: .continuous))
    }
}
#endif
