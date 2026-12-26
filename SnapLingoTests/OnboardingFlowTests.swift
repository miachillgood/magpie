//
//  OnboardingFlowTests.swift
//  SnapLingoTests
//

import Foundation
import Testing
@testable import SnapLingo

// MARK: - 引导顺序

@MainActor
struct OnboardingFlowTests {
    /// 手机是中文、日文这些时不问母语，只有两步
    @Test func languageIsOnlyAskedWhenThePhoneIsInEnglish() {
        #expect(OnboardingFlow.steps(asksLanguage: false) == [.welcome, .circle])
        #expect(OnboardingFlow.steps(asksLanguage: true) == [.welcome, .language, .circle])
        #expect(OnboardingFlow.next(after: .welcome, asksLanguage: false) == .circle)
        #expect(OnboardingFlow.next(after: .welcome, asksLanguage: true) == .language)
    }

    @Test func circlingWordsIsLast() {
        #expect(OnboardingFlow.next(after: .circle, asksLanguage: true) == nil)
        #expect(OnboardingFlow.next(after: .circle, asksLanguage: false) == nil)
    }

    /// 英文界面的手机：语言列表里还有中文，就先猜中文
    @Test func nativeLanguageIsGuessedFromThePhonesOtherLanguages() {
        #expect(NativeLanguage.likelyNative(preferredLanguages: ["en-NZ", "zh-Hans-NZ"]) == .simplifiedChinese)
        #expect(NativeLanguage.likelyNative(preferredLanguages: ["en-NZ", "fr-FR"]) == .english)
    }

    /// 圈得越多、圈的词越简单，起点越低；一个都没圈从中间开始
    @Test func circledWordsSetTheStartingLevel() throws {
        let draft = SampleScene.firstTry(language: .simplifiedChinese)
        let candidates = try #require(draft.extraction).candidates
        #expect(candidates.count == 7)
        #expect(candidates.allSatisfy { !$0.gloss.isEmpty && $0.sampleTranslation?.isEmpty == false })
        let levels = Dictionary(uniqueKeysWithValues: candidates.compactMap { c in c.cefr.map { (c.word, $0) } })
        func level(_ words: String...) -> CEFRLevel {
            LevelService.firstLevel(circled: words.compactMap { levels[$0] }, shown: Array(levels.values))
        }
        #expect(level() == .b1)
        #expect(level("leavened") == .b2)
        #expect(level("leavened", "glaze") == .b2)
        #expect(level("sourdough", "almond", "glaze") == .b1)
        #expect(level("blueberry", "almond", "seasonal") == .a2)
        #expect(level("sourdough", "almond", "glaze", "leavened", "savoury", "seasonal", "blueberry") == .a1)
    }
}
