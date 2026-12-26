//
//  OnboardingView.swift
//  SnapLingo
//

import SwiftUI
import SwiftData

/// 首次启动：欢迎 →（登录）→ 母语 → 圈出不认识的词（顺序见 OnboardingFlow）
struct OnboardingView: View {
    @Bindable var settings: UserSettings
    @Environment(\.modelContext) private var context
    /// 第一步（根页面）；之后每一步 push 进导航栈，左上角返回和边缘右滑都能回到上一步
    private let firstStep: OnboardingStep = {
        #if DEBUG
        OnboardingDebug.initialStep
        #else
        .welcome
        #endif
    }()
    @State private var path: [OnboardingStep] = []
    @Environment(\.pickle) private var pickle
    /// 选的母语和界面语言不一样时，最后问要不要把界面也换过去
    @State private var askInterface: NativeLanguage?
    /// 最后一步点的是「去拍第一张」
    @State private var wantsCamera = false
    @Environment(AppCoordinator.self) private var coordinator

    private let accountsEnabled = AccountFeatures.isEnabled

    var body: some View {
        NavigationStack(path: $path) {
            stepView(firstStep)
                .toolbarVisibility(.hidden, for: .navigationBar)
                .navigationDestination(for: OnboardingStep.self) { step in
                    stepView(step)
                }
        }
        // 不管换不换都先走完引导（标记完成并保存），跳去设置后 App 重开就直接进首页
        .interfaceLanguagePrompt($askInterface, onDecide: finish)
    }

    @ViewBuilder
    private func stepView(_ step: OnboardingStep) -> some View {
        ZStack {
            pickle.paper.ignoresSafeArea()
            switch step {
            case .welcome:
                WelcomeStep { advance(from: step) }
            case .login:
                loginStep
            case .language:
                LanguageStep(selection: $settings.nativeLanguage) { advance(from: step) }
            case .circle:
                CircleStep(settings: settings) { takePhoto in
                    wantsCamera = takePhoto
                    complete()
                }
            }
        }
        // 插画页没有标题，只留系统的返回按钮
        .navigationBarTitleDisplayMode(.inline)
    }

    /// 账号服务上线前（阶段 D）只在调试预览里出现，用假的验证码服务
    @ViewBuilder
    private var loginStep: some View {
        #if DEBUG
        LoginFlowView(actions: .preview, onApple: { result in
            if case .signedIn = AppleAccount.handle(result, settings: settings, context: context) { advance(from: .login) }
        }, onDone: { advance(from: .login) })
        #else
        Color.clear.onAppear { advance(from: .login) }
        #endif
    }

    /// 手机界面不是英文，说明母语就是它，不用再问
    private var asksLanguage: Bool {
        #if DEBUG
        if OnboardingDebug.initialStep == .language { return true }
        #endif
        return InterfaceLanguage.current == .english
    }

    private func advance(from step: OnboardingStep) {
        guard let next = OnboardingFlow.next(after: step, accountsEnabled: accountsEnabled, asksLanguage: asksLanguage) else {
            complete()
            return
        }
        if next == .language, settings.nativeLanguage == .english {
            settings.nativeLanguage = .likelyNative()
        }
        try? context.save()
        path.append(next)
    }

    private func complete() {
        if settings.nativeLanguage != InterfaceLanguage.current {
            askInterface = settings.nativeLanguage
        } else {
            finish()
        }
    }

    private func finish() {
        settings.onboardingCompleted = true
        try? context.save()
        StudyReminder.refresh(context: context)
        guard wantsCamera else { return }
        // 等首页出来再打开相机
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            coordinator.startScan()
        }
    }
}

/// 引导、小测这些整页流程的底色
struct OnboardingBackground: View {
    @Environment(\.pickle) private var pickle

    var body: some View {
        pickle.paper.ignoresSafeArea()
    }
}
