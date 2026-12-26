//
//  AccountTests.swift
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
        #expect(OnboardingFlow.steps(accountsEnabled: false, asksLanguage: false) == [.welcome, .circle])
        #expect(OnboardingFlow.steps(accountsEnabled: false, asksLanguage: true) == [.welcome, .language, .circle])
        #expect(OnboardingFlow.next(after: .welcome, accountsEnabled: false, asksLanguage: false) == .circle)
        #expect(OnboardingFlow.next(after: .welcome, accountsEnabled: false, asksLanguage: true) == .language)
    }

    @Test func loginSitsRightAfterWelcome() {
        #expect(OnboardingFlow.steps(accountsEnabled: true, asksLanguage: true) == [.welcome, .login, .language, .circle])
        #expect(OnboardingFlow.next(after: .login, accountsEnabled: true, asksLanguage: false) == .circle)
    }

    @Test func circlingWordsIsLast() {
        #expect(OnboardingFlow.next(after: .circle, accountsEnabled: true, asksLanguage: true) == nil)
        #expect(OnboardingFlow.next(after: .circle, accountsEnabled: false, asksLanguage: false) == nil)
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

// MARK: - 登录输入

@MainActor
struct AccountInputTests {
    private let nz = PhoneRegion.defaultRegion(for: "NZ")
    private let uk = PhoneRegion.defaultRegion(for: "GB")

    @Test func phoneNumbersBecomeE164() {
        #expect(AccountInput.e164(national: "021 234 5678", region: nz) == "+64212345678")
        #expect(AccountInput.e164(national: "21-234-5678", region: nz) == "+64212345678")
        // 连区号一起输入也认
        #expect(AccountInput.e164(national: "+64 21 234 5678", region: nz) == "+64212345678")
        #expect(AccountInput.e164(national: "07911 123456", region: uk) == "+447911123456")
        #expect(AccountInput.e164(national: "44 7911 123456", region: uk) == "+447911123456")
    }

    @Test func tooShortOrTooLongNumbersAreRejected() {
        #expect(AccountInput.e164(national: "12345", region: nz) == nil)
        #expect(AccountInput.e164(national: "", region: nz) == nil)
        #expect(AccountInput.e164(national: "1234567890123", region: nz) == nil)
    }

    @Test func maskedPhoneKeepsOnlyTheEnds() {
        #expect(AccountInput.maskedPhone("+64212345678", region: nz) == "+64 21 •••• 678")
    }

    @Test func defaultRegionFollowsTheDeviceAndFallsBackToNewZealand() {
        #expect(PhoneRegion.defaultRegion(for: "AU").dialCode == "61")
        #expect(PhoneRegion.defaultRegion(for: "au").code == "AU")
        #expect(PhoneRegion.defaultRegion(for: "CN").code == "NZ")
        #expect(PhoneRegion.defaultRegion(for: nil).code == "NZ")
    }

    @Test func emailValidation() {
        #expect(AccountInput.isValidEmail("mia@example.com"))
        #expect(AccountInput.isValidEmail("  mia.m+words@uni.ac.nz "))
        #expect(!AccountInput.isValidEmail("mia@example"))
        #expect(!AccountInput.isValidEmail("mia example.com"))
        #expect(!AccountInput.isValidEmail("@example.com"))
        #expect(AccountInput.normalizedEmail(" Mia@Example.COM ") == "mia@example.com")
    }

    @Test func codesKeepSixDigitsOnly() {
        #expect(AccountInput.sanitizedCode("12 34 56") == "123456")
        #expect(AccountInput.sanitizedCode("Your code is 482913.") == "482913")
        #expect(AccountInput.sanitizedCode("1234567") == "123456")
        #expect(AccountInput.sanitizedCode("１２３") == "")
    }
}
