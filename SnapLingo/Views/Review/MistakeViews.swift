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
                        PickleBag().frame(width: 150)
                        Text("错词都练对了")
                            .font(.body.weight(.heavy))
                            .foregroundStyle(Theme.homeInk)
                        Text("复习时点了「不会」的词会出现在这里")
                            .font(.subheadline)
                            .foregroundStyle(Theme.homeMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                } else {
                    VStack(spacing: 10) {
                        ForEach(words) { word in
                            NavigationLink(value: word) {
                                MistakeRow(word: word)
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                    .padding(.top, 8)
                }
            }
            .padding(.horizontal, Spacing.lg)
            .padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
        .background(Theme.mist.ignoresSafeArea())
        // 和同一栈里的词库、场景页一样用系统导航栏（返回按钮、边缘右滑）
        .navigationTitle("错词重练")
        .navigationSubtitle(Text("\(words.count) 个词"))
        .safeAreaInset(edge: .bottom) {
            if !words.isEmpty {
                PrimaryButton(title: "开始重练") {
                    coordinator.startStudy(.words(words.map(\.id)))
                }
                .padding(.horizontal, Spacing.lg)
                .padding(.bottom, Spacing.xs)
            }
        }
    }
}

private struct MistakeRow: View {
    var word: VocabWord

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: word.word)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.homeInk)
                if !word.gloss.isEmpty {
                    Text(verbatim: word.gloss)
                        .font(.footnote)
                        .foregroundStyle(Theme.homeMuted)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.homeInk.opacity(0.6))
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 62)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sheet, in: .rect(cornerRadius: 18, style: .continuous))
    }
}
