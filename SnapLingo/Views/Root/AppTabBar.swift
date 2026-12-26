//
//  AppTabBar.swift
//  SnapLingo
//
//  底部导航：记录 ·（拍照）· 复习。
//  两边只有字；正中间是一颗 Liquid Glass 的圆按钮，亮色只留给它。
//  「我的」在首页右上角。
//

import SwiftUI

struct AppTabBar: View {
    /// true：用系统的 Liquid Glass 标签栏 + 右边的圆形快门（系统标签栏没法把按钮放正中间）；
    /// false：用下面这条，拍照在正中间
    static let usesSystemTabBar = false

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.pickle) private var pickle
    @State private var shots = 0

    var body: some View {
        HStack(spacing: 0) {
            tab(.home, title: "记录", symbol: "photo.on.rectangle.angled", alignment: .leading)
            shutter
            tab(.review, title: "复习", symbol: "rectangle.on.rectangle.angled", alignment: .trailing)
        }
        .padding(.horizontal, 24)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .accessibilityElement(children: .contain)
        .sensoryFeedback(.selection, trigger: coordinator.selectedTab)
        .sensoryFeedback(.impact(weight: .medium), trigger: shots)
    }

    private var shutter: some View {
        Button {
            shots += 1
            coordinator.startScan()
        } label: {
            Image(systemName: "camera")
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(pickle.onAccent)
                .frame(width: 64, height: 64)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(pickle.accent).interactive(), in: .circle)
        .accessibilityLabel("拍一拍，扫描新场景")
    }

    private func tab(_ tab: AppTab, title: LocalizedStringKey, symbol: String, alignment: Alignment) -> some View {
        let selected = coordinator.selectedTab == tab
        let badge = tab == .review && coordinator.reviewPending
        return Button {
            withAnimation(.snappy(duration: 0.3)) { coordinator.selectedTab = tab }
        } label: {
            Text(title)
                .font(.body.weight(selected ? .bold : .medium))
                .foregroundStyle(selected ? pickle.ink : pickle.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .overlay(alignment: .topTrailing) {
                    // 今天还有要复习的词
                    if badge {
                        Circle().fill(pickle.line)
                            .frame(width: 7, height: 7)
                            .offset(x: 11, y: 1)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 56, alignment: alignment)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // 系统字号调得很大时，长按底部按钮会弹出大图标，和系统标签栏一样
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
        .accessibilityLabel(title)
        .accessibilityValue(badge ? "有待复习的词" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension View {
    /// 放在每个标签页 NavigationStack 的根页面上（放在 NavigationStack 外面时，
    /// 让出的空间传不进去，列表最后几行会被导航挡住）。进入详情页时导航随之隐藏
    @ViewBuilder
    func appTabBar() -> some View {
        if AppTabBar.usesSystemTabBar {
            self
        } else {
            modifier(AppTabBarInset())
        }
    }

    /// 放在标签页最外层：整个标签页（包括详情页）都不显示系统标签栏
    @ViewBuilder
    func hidingSystemTabBar() -> some View {
        if AppTabBar.usesSystemTabBar {
            self
        } else {
            toolbarVisibility(.hidden, for: .tabBar)
        }
    }
}

private struct AppTabBarInset: ViewModifier {
    @Environment(\.pickle) private var pickle

    func body(content: Content) -> some View {
        content.pickleBottomBar(over: pickle.paper) { AppTabBar() }
    }
}

/// 系统标签栏：往下滚时缩小
struct SystemTabBarChrome: ViewModifier {
    func body(content: Content) -> some View {
        if AppTabBar.usesSystemTabBar {
            content.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
    }
}
