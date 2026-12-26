//
//  MeView.swift
//  SnapLingo
//
//  「我的」：头像和名字、一句话总结、我的英语，下面是系统样式的设置分组。
//  不用登录：单词和照片都在这台手机上。
//

import SwiftData
import SwiftUI

struct MeView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pickle) private var pickle
    @Query(sort: \UserSettings.createdAt) private var settingsRows: [UserSettings]
    @Query private var words: [VocabWord]
    @Query(sort: \Scan.createdAt) private var allScans: [Scan]

    @State private var showingLevelTest = false
    @State private var showingAvatarPicker = false
    @State private var editingNickname = false
    @State private var nicknameDraft = ""
    #if DEBUG
    @State private var showingPrivacy = false
    #endif

    private var photoCount: Int { allScans.count { !$0.isSamplePhoto && !$0.isVoice } }

    var body: some View {
        NavigationStack {
            Group {
                if let settings = settingsRows.first {
                    content(settings)
                } else {
                    ProgressView()
                }
            }
            .background(pickle.paper.ignoresSafeArea())
        }
        // 图标、选择器、关闭按钮用墨色，和首页一致（系统默认会用橙色主色）
        .tint(pickle.ink)
    }

    private static let footerID = "footer"

    private func content(_ settings: UserSettings) -> some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    VStack(alignment: .leading, spacing: 0) {
                        ProfileHeader(
                            settings: settings,
                            onAvatar: { showingAvatarPicker = true },
                            onName: {
                                nicknameDraft = settings.nickname
                                editingNickname = true
                            }
                        )
                        MeSummary(words: words.count, photos: photoCount)
                            .padding(.top, 30)
                        LevelLine(settings: settings) { showingLevelTest = true }
                            .padding(.top, 28)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 6, trailing: 4))
                .listRowSeparator(.hidden)

                LearningSettings(settings: settings)
                AppSettings()
                DataSettings(words: words)
                HelpSettings()

                Section {
                    VStack(spacing: 8) {
                        PickleMark().frame(width: 46)
                        Text(verbatim: "Pickle \(Bundle.main.shortVersion)")
                            .font(.footnote)
                            .foregroundStyle(pickle.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .id(Self.footerID)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .navigationTitle(Text(verbatim: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
            }
            .sheet(isPresented: $showingAvatarPicker) {
                AvatarPickerSheet(settings: settings)
                    .presentationDetents([.height(360)])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingLevelTest) {
                NavigationStack {
                    LevelTestView { score in
                        settings.levelScore = score
                        settings.assessmentCompleted = true
                        try? context.save()
                        showingLevelTest = false
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showingLevelTest = false }
                        }
                    }
                }
            }
            .alert("昵称", isPresented: $editingNickname) {
                TextField("给自己起个名字", text: $nicknameDraft)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    settings.nickname = nicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    try? context.save()
                }
            }
            #if DEBUG
            .task {
                guard ProcessInfo.processInfo.arguments.contains("mebottom") else { return }
                try? await Task.sleep(for: .milliseconds(900))
                proxy.scrollTo(Self.footerID, anchor: .bottom)
            }
            .navigationDestination(isPresented: $showingPrivacy) { PrivacyPage() }
            .onAppear {
                showingPrivacy = ProcessInfo.processInfo.arguments.contains("privacy")
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("leveltest") || arguments.contains("levelresult") { showingLevelTest = true }
            }
            #endif
        }
    }
}

// MARK: - 一句话总结

/// 「到现在我捡到了 / **40 个词**，9 张照片」
private struct MeSummary: View {
    var words: Int
    var photos: Int
    @Environment(\.pickle) private var pickle

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if words == 0 {
                PickleTitle(text: String(localized: "me.summary.empty", defaultValue: "袋子里**还没有词**", comment: "Me page, before any word is saved. The part inside ** ** is italic"), style: .serif, size: 29)
            } else {
                PickleTitle(text: String(localized: "me.summary.first", defaultValue: "到现在我捡到了", comment: "Me page, first line of two: 'So far I've picked up' / '**40 words**, 9 photos'"), style: .serif, size: 29)
                PickleTitle(text: second, style: .serif, size: 29)
            }
        }
        .foregroundStyle(pickle.ink)
        .accessibilityElement(children: .combine)
    }

    private var second: String {
        let wordPart = words == 1
            ? String(localized: "me.summary.word", defaultValue: "**1 个词**", comment: "Me page, second line when there is exactly one word. Keep the ** **")
            : String(localized: "me.summary.words", defaultValue: "**\(words) 个词**", comment: "Me page, second line: number of words. Keep the ** **")
        guard photos > 0 else { return wordPart }
        let photoPart = photos == 1
            ? String(localized: "me.summary.photo", defaultValue: "1 张照片", comment: "Me page, second line: exactly one photo")
            : String(localized: "me.summary.photos", defaultValue: "\(photos) 张照片", comment: "Me page, second line: number of photos")
        return String(localized: "me.summary.both", defaultValue: "\(wordPart)，\(photoPart)", comment: "Me page, second line: words and photos joined, like '40 words, 9 photos'")
    }
}

// MARK: - 我的英语

/// 「我的英语 [进阶]   测一下」，下面一笔画到现在的位置
private struct LevelLine: View {
    var settings: UserSettings
    var onTest: () -> Void

    @Environment(\.pickle) private var pickle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        let level = settings.level
        let progress = level.next == nil ? 1 : CEFRLevel.progressWithinLevel(score: settings.levelScore)
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    name(level)
                    Spacer(minLength: 16)
                    test
                }
                VStack(alignment: .leading, spacing: 2) {
                    name(level)
                    test
                }
                // 字调得很大的时候：等级另起一行
                VStack(alignment: .leading, spacing: 8) {
                    label
                    badge(level)
                    test
                }
            }
            ZStack {
                StrokeLine().stroke(pickle.block, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                StrokeLine()
                    .trim(from: 0, to: shown || reduceMotion ? max(progress, 0.03) : 0)
                    .stroke(pickle.line, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .animation(.easeOut(duration: 0.8).delay(0.2), value: shown)
            }
            .frame(height: 16)
            .padding(.horizontal, 4)
            .accessibilityElement()
            .accessibilityLabel(level.next.map { String(localized: "离「\($0.displayName)」还差一点") } ?? String(localized: "已经是最高等级了"))
            .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
            Text(level.summary)
                .font(.subheadline)
                .foregroundStyle(pickle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { shown = true }
    }

    private func name(_ level: CEFRLevel) -> some View {
        HStack(spacing: 18) {
            label
            badge(level)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private var label: some View {
        Text("me.english", comment: "Me page: label before the level name, like 'My English  Intermediate'")
            .font(.title3.weight(.semibold))
            .foregroundStyle(pickle.ink)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }

    private func badge(_ level: CEFRLevel) -> some View {
        Text(level.displayName)
            .font(.title3.weight(.semibold))
            .foregroundStyle(pickle.onAccent)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .marked(true, color: pickle.accent)
    }

    private var test: some View {
        Button(action: onTest) {
            Text("me.test", comment: "Me page: link that opens the 30-second level check")
                .font(.subheadline)
                .underline()
                .foregroundStyle(pickle.muted)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// 一条不太直的横线
private struct StrokeLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + 1))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.midY),
            control1: CGPoint(x: rect.minX + rect.width * 0.26, y: rect.midY - 2),
            control2: CGPoint(x: rect.minX + rect.width * 0.72, y: rect.midY + 3)
        )
        return path
    }
}

extension Bundle {
    var appVersion: String {
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(shortVersion) (\(build))"
    }

    var shortVersion: String {
        infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
}
