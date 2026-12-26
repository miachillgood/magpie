//
//  MeSettings.swift
//  SnapLingo
//
//  「我的」下半页的四组设置：学习、App、我的东西、帮助。
//  用系统的分组列表：开关、选择器、点按的反馈都和 iPhone 设置一样，只换成主题的颜色。
//

import SwiftData
import SwiftUI

/// 会打开另一页或面板的一行：图标、名字、现在的值、箭头
private struct OpenRow: View {
    var title: LocalizedStringKey
    var symbol: String
    var value: String?
    /// 跳出 App 时用斜箭头
    var leavesApp = false
    var action: () -> Void

    @Environment(\.pickle) private var pickle

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Label(title, systemImage: symbol)
                    .foregroundStyle(pickle.ink)
                Spacer(minLength: 8)
                if let value {
                    Text(verbatim: value)
                        .foregroundStyle(pickle.muted)
                        .lineLimit(1)
                }
                Image(systemName: leavesApp ? "arrow.up.forward" : "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(pickle.muted.opacity(0.7))
            }
            .contentShape(.rect)
        }
    }
}

// MARK: - 学习

struct LearningSettings: View {
    @Bindable var settings: UserSettings

    @Environment(\.modelContext) private var context
    @Environment(\.pickle) private var pickle
    @State private var notificationsDenied = false
    @State private var editingGoal = false

    var body: some View {
        Section {
            OpenRow(title: "每天学新词", symbol: "plus", value: "\(settings.newWordsPerDay)") { editingGoal = true }
            Picker(selection: $settings.maxReviewsPerDay) {
                ForEach([30, 50, 100, 200, 500], id: \.self) { count in
                    Text("\(count) 个").tag(count)
                }
            } label: {
                Label("每天最多复习", systemImage: "arrow.2.squarepath")
            }
            Toggle(isOn: Binding(
                get: { settings.reminderEnabled },
                set: { enabled in Task { await setReminder(enabled) } }
            )) {
                Label {
                    Text("每日提醒")
                    if notificationsDenied {
                        Text("通知权限已关闭，请在系统设置里允许")
                    }
                } icon: {
                    Image(systemName: "bell")
                }
            }
            .tint(pickle.line)
            if settings.reminderEnabled {
                DatePicker(selection: $settings.reminderTime, displayedComponents: .hourAndMinute) {
                    Label("提醒时间", systemImage: "clock")
                }
            }
            // 绑到 accent 而不是 accentRaw：旧版本存的 en-NZ 等值会被映射成现有选项，不会显示成空白
            Picker(selection: Binding(
                get: { settings.accent },
                set: { settings.accent = $0 }
            )) {
                ForEach(SpeechAccent.allCases) { accent in
                    Text(accent.title).tag(accent)
                }
            } label: {
                Label("口音", systemImage: "waveform")
            }
            Button {
                SpeechService.shared.accent = settings.accent
                SpeechService.shared.speak("Could I get a flat white, please?")
            } label: {
                Label("试听一句", systemImage: "speaker.wave.2")
                    .foregroundStyle(pickle.ink)
            }
            // 新加的词用这种语言解释，已经有解释的词不变
            Picker(selection: Binding(
                get: { settings.nativeLanguage },
                set: { settings.nativeLanguage = $0 }
            )) {
                ForEach(NativeLanguage.allCases) { language in
                    Text(verbatim: language.endonym).tag(language)
                }
            } label: {
                Label {
                    Text("me.explainIn", comment: "Me page setting: which language word meanings are written in")
                } icon: {
                    Image(systemName: "character.book.closed")
                }
            }
        } header: {
            Text("me.section.learning", comment: "Me page section title: study settings")
                .font(.subheadline)
                .foregroundStyle(pickle.muted)
        }
        .foregroundStyle(pickle.ink)
        .listRowBackground(pickle.card)
        .sheet(isPresented: $editingGoal) { DailyGoalSheet(settings: settings) }
        .onChange(of: settings.maxReviewsPerDay) { try? context.save() }
        .onChange(of: settings.nativeLanguageRaw) { try? context.save() }
        .onChange(of: settings.reminderHour) { try? context.save(); StudyReminder.refresh(context: context) }
        .onChange(of: settings.reminderMinute) { try? context.save(); StudyReminder.refresh(context: context) }
        .onChange(of: settings.accentRaw) {
            SpeechService.shared.accent = settings.accent
            try? context.save()
        }
    }

    private func setReminder(_ enabled: Bool) async {
        if enabled {
            let granted = await NotificationService.requestAuthorization()
            notificationsDenied = !granted
            settings.reminderEnabled = granted
        } else {
            settings.reminderEnabled = false
        }
        try? context.save()
        StudyReminder.refresh(context: context)
    }
}

// MARK: - App

struct AppSettings: View {
    @Environment(\.pickle) private var pickle
    @AppStorage(HomeTheme.storageKey) private var themeRaw = HomeTheme.standard.rawValue
    @AppStorage(AIConsent.storageKey) private var consentRaw = AIConsent.State.undecided.rawValue
    @State private var showingConsent = false

    var body: some View {
        Section {
            NavigationLink {
                ThemePage()
            } label: {
                HStack {
                    Label("主题色", systemImage: "paintpalette")
                    Spacer(minLength: 8)
                    ThemeBlob(theme: HomeTheme(storedValue: themeRaw), side: 28, selected: false)
                }
            }
            // 打开时先看一遍说明再同意；关掉立刻生效
            Toggle(isOn: Binding(
                get: { consentRaw == AIConsent.State.granted.rawValue },
                set: { on in
                    if on { showingConsent = true } else { consentRaw = AIConsent.State.declined.rawValue }
                }
            )) {
                Label {
                    Text("AI 挑词和释义")
                    Text("识别出的文字会发给 Anthropic 的 Claude")
                } icon: {
                    Image(systemName: "sparkles")
                }
            }
            .tint(pickle.line)
            // 界面语言跟随 iOS，这里只是跳到 iPhone 设置里 Pickle 那一页
            OpenRow(title: "界面语言", symbol: "character.bubble", value: InterfaceLanguage.current.endonym, leavesApp: true) {
                InterfaceLanguage.openSystemSettings()
            }
            .accessibilityHint("在 iPhone 设置里更改")
        } header: {
            Text("me.section.app", comment: "Me page section title: settings about the app itself")
                .font(.subheadline)
                .foregroundStyle(pickle.muted)
        }
        .foregroundStyle(pickle.ink)
        .listRowBackground(pickle.card)
        .sheet(isPresented: $showingConsent) { AIConsentSheet() }
    }
}

// MARK: - 我的东西

struct DataSettings: View {
    var words: [VocabWord]

    @Environment(\.modelContext) private var context
    @Environment(\.pickle) private var pickle
    @State private var confirmingWipe = false
    @State private var wipeFailed = false

    var body: some View {
        Section {
            ShareLink(item: WordExportFile(rows: WordExport.rows(from: words)), preview: SharePreview(Text("Pickle 单词"))) {
                Label {
                    Text("导出单词")
                    Text("表格文件，可以导入 Anki")
                } icon: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
            .disabled(words.isEmpty)
            #if DEBUG
            Button("导入示例数据", systemImage: "wand.and.stars") {
                DemoData.seed(into: context)
            }
            #endif
            Button("清空所有数据", systemImage: "trash", role: .destructive) {
                confirmingWipe = true
            }
            .foregroundStyle(.red)
        } header: {
            Text("me.section.things", comment: "Me page section title: the user's own words and photos")
                .font(.subheadline)
                .foregroundStyle(pickle.muted)
        } footer: {
            Text("照片和单词只存在这台手机上。")
        }
        .foregroundStyle(pickle.ink)
        .listRowBackground(pickle.card)
        .alert("未能清空学习数据，请重试。", isPresented: $wipeFailed) { Button("好") {} }
        .confirmationDialog("清空所有场景、单词和学习记录？", isPresented: $confirmingWipe, titleVisibility: .visible) {
            Button("清空", role: .destructive) {
                do {
                    try WordLibrary.wipeAll(context)
                    SpotlightIndexer.reindex([])
                    StudyReminder.refresh(context: context)
                } catch { wipeFailed = true }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("清空后不能恢复。头像、昵称和设置会保留。")
        }
    }
}

// MARK: - 帮助

/// 上架以后才有的两个地址；没填之前那一行不出现，不会点了没反应
enum PickleContact {
    /// 收反馈的邮箱
    static let email: String? = nil
    /// App Store 里的编号，用来打开评分页
    static let appStoreID: String? = nil
}

struct HelpSettings: View {
    @Environment(\.pickle) private var pickle
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            if let email = PickleContact.email, let url = URL(string: "mailto:\(email)?subject=Pickle%20\(Bundle.main.shortVersion)") {
                OpenRow(title: "me.feedback", symbol: "bubble.left", leavesApp: true) { openURL(url) }
            }
            if let id = PickleContact.appStoreID, let url = URL(string: "https://apps.apple.com/app/id\(id)?action=write-review") {
                OpenRow(title: "me.rate", symbol: "star", leavesApp: true) { openURL(url) }
            }
            NavigationLink {
                PrivacyPage()
            } label: {
                Label {
                    Text("me.privacy", comment: "Me page row and page title: what the app keeps and sends")
                } icon: {
                    Image(systemName: "lock")
                }
            }
        } header: {
            Text("me.section.help", comment: "Me page section title: feedback, rating, privacy")
                .font(.subheadline)
                .foregroundStyle(pickle.muted)
        }
        .foregroundStyle(pickle.ink)
        .listRowBackground(pickle.card)
    }
}

/// 说清楚什么留在手机上、什么会发出去。上架前还要有一份正式的隐私政策网页
struct PrivacyPage: View {
    @Environment(\.pickle) private var pickle

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                PickleTitle(text: String(localized: "privacy.title", defaultValue: "你的东西**归你**", comment: "Title of the privacy page. The part inside ** ** is italic"), style: .serif, size: 34)
                    .foregroundStyle(pickle.ink)
                    .padding(.bottom, 4)
                item("iphone", "privacy.phone.title", "privacy.phone.body")
                item("sparkles", "privacy.ai.title", "privacy.ai.body")
                item("mic", "privacy.voice.title", "privacy.voice.body")
                item("mappin.and.ellipse", "privacy.place.title", "privacy.place.body")
                Link(destination: AIConsent.privacyPolicyURL) {
                    Label("Anthropic 隐私政策", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(pickle.ink)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 36)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(pickle.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private func item(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(pickle.line)
                .frame(width: 28, height: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(pickle.ink)
                Text(detail).font(.callout).foregroundStyle(pickle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 主题色

/// 一个主题的小样：色块中间一点线条的颜色
struct ThemeBlob: View {
    var theme: HomeTheme
    var side: CGFloat
    var selected: Bool

    var body: some View {
        ZStack {
            PickleDrawing(name: "PickleBlob").foregroundStyle(theme.colors.block)
            Circle().fill(theme.colors.line).frame(width: side * 0.31, height: side * 0.31)
        }
        .frame(width: side, height: side)
        .overlay {
            if selected {
                WordRing(lineWidth: side > 60 ? 3.2 : 2.2).padding(-side * 0.14)
            }
        }
    }
}
