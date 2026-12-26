//
//  WidgetViews.swift
//  WidgetShared
//
//  小组件长什么样。放在两边共用的文件夹里，App 里也能预览（-screen widgets）。
//

import AppIntents
import SwiftUI
import WidgetKit

// MARK: - 捡到的词

/// 小号：一个词和它的意思，角上一个袋子
struct WordWidgetSmall: View {
    var card: WatchCard?
    @Environment(\.pickle) private var pickle

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Spacer(minLength: 0)
                PickleBag()
                    .frame(width: 66)
                    .offset(x: 6, y: -4)
            }
            Spacer(minLength: 0)
            if let card {
                Text(verbatim: card.word)
                    .font(.custom(PickleFont.serif, fixedSize: 32))
                    .kerning(-0.8)
                    .foregroundStyle(pickle.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .widgetAccentable()
                Text(verbatim: card.meaning)
                    .font(.subheadline)
                    .foregroundStyle(pickle.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Text("去捡一个词", comment: "Widget before any word has been saved")
                    .font(.headline)
                    .foregroundStyle(pickle.ink)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// 中号：左边袋子里掉出纸条，右边意思和一句例句
struct WordWidgetMedium: View {
    var card: WatchCard?
    @Environment(\.pickle) private var pickle

    var body: some View {
        if let card {
            HStack(spacing: 6) {
                WordSlipBag(word: card.word)
                    .frame(width: 236)
                    .padding(.leading, -46)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: card.meaning)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(pickle.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    if !card.example.isEmpty {
                        Text(verbatim: card.example)
                            .font(.custom(PickleFont.serif, fixedSize: 15))
                            .foregroundStyle(pickle.muted)
                            .lineLimit(3)
                            .minimumScaleFactor(0.85)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            EmptyWidgetRow()
        }
    }
}

private struct EmptyWidgetRow: View {
    @Environment(\.pickle) private var pickle

    var body: some View {
        HStack(spacing: 14) {
            PickleBag().frame(width: 130)
            Text("去捡一个词", comment: "Widget before any word has been saved")
                .font(.title3.weight(.bold))
                .foregroundStyle(pickle.ink)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 直接复习

/// 中号：先只给看单词，点「看意思」翻开，再点「忘了 / 记得」，不用打开 App
struct ReviewWidgetMedium: View {
    var card: WatchCard?
    var revealed: Bool
    /// 今天还剩几个
    var remaining: Int
    @Environment(\.pickle) private var pickle

    var body: some View {
        if let card {
            HStack(spacing: 6) {
                WordSlipBag(word: card.word)
                    .frame(width: 236)
                    .padding(.leading, -46)
                    .id(card.id)
                    .transition(.push(from: .leading))
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: revealed ? card.meaning : String(localized: "还剩 \(remaining) 个", comment: "Review widget: how many words are left today"))
                        .font(revealed ? .headline : .subheadline)
                        .foregroundStyle(revealed ? pickle.ink : pickle.muted)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.opacity)
                    if revealed {
                        HStack(spacing: 6) {
                            Button(intent: RateWordIntent(wordID: card.id, remembered: false)) {
                                label(Text("忘了", comment: "Review widget button: I forgot this word"), prominent: false)
                            }
                            Button(intent: RateWordIntent(wordID: card.id, remembered: true)) {
                                label(Text("记得", comment: "Review widget button: I remember this word"), prominent: true)
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button(intent: RevealWordIntent(wordID: card.id)) {
                            label(Text("看意思", comment: "Review widget button: show the meaning"), prominent: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            HStack(spacing: 14) {
                PickleBag().frame(width: 130)
                Text("今天学完了", comment: "Review widget when nothing is left to study today")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(pickle.ink)
                Spacer(minLength: 0)
            }
        }
    }

    private func label(_ text: Text, prominent: Bool) -> some View {
        text
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(prominent ? pickle.paper : pickle.ink)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(prominent ? pickle.ink : pickle.block, in: .capsule)
            .widgetAccentable(prominent)
    }
}

// MARK: - 锁屏

/// 锁屏长条：单词 + 意思
struct WordAccessoryRectangular: View {
    var card: WatchCard?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let card {
                Text(verbatim: card.word)
                    .font(.custom(PickleFont.serif, fixedSize: 23))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .widgetAccentable()
                Text(verbatim: card.meaning)
                    .font(.subheadline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Text("去捡一个词", comment: "Widget before any word has been saved").font(.headline)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// 锁屏圆形：今天学了多少，中间写还剩几个
struct ReviewAccessoryCircular: View {
    var done: Int
    var total: Int

    var body: some View {
        Gauge(value: Double(done), in: 0...Double(max(total, 1))) {
            Image(systemName: "rectangle.on.rectangle.angled")
        } currentValueLabel: {
            if total > done {
                Text(total - done, format: .number)
            } else {
                Image(systemName: "checkmark")
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }
}
