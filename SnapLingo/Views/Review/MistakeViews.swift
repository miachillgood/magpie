//
//  MistakeViews.swift
//  SnapLingo
//
//  错词重练：最近一次点了「不会」、还没答对的词（MeStats.mistakeWordIDs）。
//  复习页上写着前几个（TrickyWords），点进去是整张列表，底部「开始重练」。练对了自动移出列表。
//  没有错词时入口不显示。
//

import SwiftUI
import SwiftData

/// 全部错词：一行一个词和释义，点进去看详情；底部「开始重练」
struct MistakesView: View {
    @Query private var allWords: [VocabWord]
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.pickle) private var pickle

    private var words: [VocabWord] {
        let ids = MeStats.mistakeWordIDs(allWords.map { MistakeRecord(id: $0.id, mistakeAt: $0.mistakeAt, excludedFromReview: $0.excludedFromReview) })
        let byID = Dictionary(allWords.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    var body: some View {
        let words = words
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if words.isEmpty {
                    VStack(spacing: 10) {
                        PickleBag().frame(width: 170)
                        Text("错词都练对了")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(pickle.ink)
                        Text("复习时点了「不会」的词会出现在这里")
                            .font(.callout)
                            .foregroundStyle(pickle.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                } else {
                    PickleTitle(text: String(localized: "review.tricky", defaultValue: "老是**记不住的**", comment: "Section title on the Review tab: words the user keeps getting wrong. The part inside ** ** is italic"), style: .serif, size: 36)
                        .foregroundStyle(pickle.ink)
                    Text("\(words.count) 个词")
                        .font(.callout)
                        .foregroundStyle(pickle.muted)
                        .padding(.top, 2)
                        .padding(.bottom, 12)
                    ForEach(words) { word in
                        NavigationLink(value: word) {
                            WordRow(word: word)
                                .padding(.vertical, 13)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        Rectangle().fill(pickle.block).frame(height: 1)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 6)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(pickle.paper.ignoresSafeArea())
        .navigationTitle(Text(verbatim: ""))
        .navigationBarTitleDisplayMode(.inline)
        .pickleBottomBar(over: pickle.paper) {
            if !words.isEmpty {
                PickleBottomButton(title: String(localized: "开始重练")) {
                    coordinator.startStudy(.words(words.map(\.id)))
                }
            }
        }
    }
}
