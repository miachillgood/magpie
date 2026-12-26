//
//  LevelService.swift
//  SnapLingo
//

import Foundation
import SwiftData

/// 候选词在选词页里的分组
enum CandidateGroup: String, CaseIterable, Identifiable, Sendable {
    /// 在「我的等级 ~ 等级 +1」之间：最值得学
    case recommended
    /// 更难的词
    case advanced
    /// 低于水平或之前表示过认识
    case known
    /// 已经在词库里
    case saved

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recommended: String(localized: "推荐给你", comment: "Word picker group title")
        case .advanced:    String(localized: "进阶挑战", comment: "Word picker group title")
        case .known:       String(localized: "可能已经认识", comment: "Word picker group title")
        case .saved:       String(localized: "已在词库", comment: "Word picker group title")
        }
    }

    var symbol: String {
        switch self {
        case .recommended: "sparkles"
        case .advanced:    "flame"
        case .known:       "checkmark.circle"
        case .saved:       "tray.full"
        }
    }
}

struct ClassifiedCandidate: Identifiable, Hashable, Sendable {
    var candidate: WordCandidate
    var group: CandidateGroup
    var preselected: Bool
    var id: String { candidate.key }
}

/// 水平相关的规则：推荐分组、分数自适应、熟悉度记录
enum LevelService {
    static let maxPreselected = 8
    static let knownConfidence = 0.7
    static let unknownConfidence = 0.3

    // MARK: - 第一次的水平

    /// 从第一张照片上圈出来的词估一个起点：圈得越多、圈的词越简单，起点越低。
    /// 一个都没圈可能是都认识，也可能是懒得圈，先从中间开始。之后复习和选词会慢慢校准。
    static func firstLevel(circled: [CEFRLevel], shown: [CEFRLevel]) -> CEFRLevel {
        // 不认识简单的词，比不认识难的词更能说明问题
        func weight(_ level: CEFRLevel) -> Double {
            switch level {
            case .a1, .a2: 3
            case .b1: 2
            case .b2: 1.5
            case .c1, .c2: 1
            }
        }
        let all = shown.map(weight).reduce(0, +)
        guard !circled.isEmpty, all > 0 else { return .b1 }
        switch circled.map(weight).reduce(0, +) / all {
        case ..<0.25: return .b2
        case ..<0.5: return .b1
        case ..<0.8: return .a2
        default: return .a1
        }
    }

    // MARK: - 推荐（i+1）

    static func classify(
        _ candidates: [WordCandidate],
        level: CEFRLevel,
        familiarity: [String: Double],
        savedKeys: Set<String>
    ) -> [ClassifiedCandidate] {
        var preselectedCount = 0
        return candidates.map { candidate in
            let group = group(for: candidate, level: level, familiarity: familiarity, savedKeys: savedKeys)
            var preselected = false
            if group == .recommended && preselectedCount < maxPreselected {
                preselected = true
                preselectedCount += 1
            }
            if candidate.pickedFromPhoto && group != .saved {
                preselected = true
            }
            return ClassifiedCandidate(candidate: candidate, group: group, preselected: preselected)
        }
    }

    static func group(
        for candidate: WordCandidate,
        level: CEFRLevel,
        familiarity: [String: Double],
        savedKeys: Set<String>
    ) -> CandidateGroup {
        if savedKeys.contains(candidate.key) { return .saved }
        if candidate.pickedFromPhoto { return .recommended }
        if let confidence = familiarity[candidate.key] {
            if confidence >= knownConfidence { return .known }
            if confidence <= unknownConfidence { return .recommended }
        }
        let wordLevel = candidate.cefr ?? level
        if wordLevel < level { return .known }
        if wordLevel.rawValue <= level.rawValue + 1 { return .recommended }
        return .advanced
    }

    // MARK: - 分数自适应

    static func clamp(_ score: Double) -> Double { min(max(score, 0), 100) }

    /// 第一次学一个词时的反馈
    static func firstSightDelta(rating: ReviewRating, wordLevel: CEFRLevel?, userLevel: CEFRLevel) -> Double {
        guard let wordLevel else { return 0 }
        switch rating {
        case .easy where wordLevel >= userLevel:  return 0.5
        case .again where wordLevel <= userLevel: return -0.5
        default: return 0
        }
    }

    static func confidence(for rating: ReviewRating) -> Double {
        switch rating {
        case .again: 0.2
        case .hard:  0.45
        case .good:  0.75
        case .easy:  0.9
        }
    }

    // MARK: - 熟悉度存取

    static func familiarityMap(in context: ModelContext) -> [String: Double] {
        let rows = (try? context.fetch(FetchDescriptor<WordFamiliarity>())) ?? []
        return Dictionary(rows.map { ($0.normalizedForm, $0.confidence) }, uniquingKeysWith: { _, latest in latest })
    }

    static func recordFamiliarity(
        key: String,
        confidence: Double,
        source: FamiliaritySource,
        in context: ModelContext
    ) {
        let descriptor = FetchDescriptor<WordFamiliarity>(predicate: #Predicate { $0.normalizedForm == key })
        if let existing = try? context.fetch(descriptor).first {
            existing.record(confidence: confidence, source: source)
            // 主动标记应立即生效，即便以前的小测给过较低的分数。
            if source == .scanSelection {
                existing.confidence = max(existing.confidence, knownConfidence)
            }
        } else {
            context.insert(WordFamiliarity(normalizedForm: key, confidence: confidence, source: source))
        }
    }

    /// 只有主动标记才算认识，未选、取消勾选和默认未勾选均不提供水平证据。
    static func recordKnown(_ markedKeys: Set<String>, in context: ModelContext) {
        for key in markedKeys {
            recordFamiliarity(key: key, confidence: 0.95, source: .scanSelection, in: context)
        }
    }
}
