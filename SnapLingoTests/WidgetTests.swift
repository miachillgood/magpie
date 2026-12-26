//
//  WidgetTests.swift
//  SnapLingoTests
//

import Foundation
import Testing
@testable import SnapLingo

// MARK: - 小组件

@MainActor
struct WidgetTests {
    private func card(_ word: String) -> WatchCard {
        WatchCard(id: UUID(), word: word, phonetic: "", meaning: "意思", example: "", exampleTranslation: "", isNew: false)
    }

    /// 同一天原样显示；过了一天，剩下的词还在，进度从 0 重新算
    @Test func snapshotRollsOverToTheNextDay() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let snapshot = WidgetSnapshot(day: today, theme: "sand", due: [card("glaze"), card("detour")], recent: [], done: 3, total: 5)
        #expect(snapshot.current(now: today.addingTimeInterval(3600)) == snapshot)

        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        let next = snapshot.current(now: tomorrow.addingTimeInterval(60))
        #expect(next.due == snapshot.due)
        #expect(next.done == 0)
        #expect(next.total == 2)
        #expect(calendar.isDate(next.day, inSameDayAs: tomorrow))
    }

    /// 小组件上评的分，数值要和 App 里的「不会 / 会」对得上
    @Test func widgetRatingsMatchReviewRatings() {
        #expect(ReviewRating(rawValue: 0) == .again)
        #expect(ReviewRating(rawValue: 4) == .good)
    }

    @Test func linksSurviveTheRoundTrip() {
        let id = UUID()
        guard case .word(let back)? = PickleLink(PickleLink.word(id).url) else {
            Issue.record("单词链接没有读回来")
            return
        }
        #expect(back == id)
        for link in [PickleLink.review, .home, .sayIt, .camera] { #expect(PickleLink(link.url) != nil) }
        #expect(PickleLink(URL(string: "https://example.com/word/1")!) == nil)
        #expect(PickleLink(URL(string: "pickle://word/not-an-id")!) == nil)
    }

    /// 从控制中心来的「怎么说」要先收掉挡在上面的页面
    @Test func openingALinkClearsWhatIsOnTop() {
        let coordinator = AppCoordinator()
        coordinator.startStudy()
        coordinator.selectedTab = .review
        coordinator.open(.sayIt)
        #expect(coordinator.studyRequest == nil)
        #expect(coordinator.selectedTab == .home)
        #expect(coordinator.sayItRequest != nil)
    }
}
