//
//  RootView.swift
//  SnapLingo
//

import SwiftUI
import SwiftData

/// 首次启动进入引导，之后进入主界面（不需要登录）
struct RootView: View {
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var context
    @Query(sort: \UserSettings.createdAt) private var settingsRows: [UserSettings]

    private struct Incoming: Identifiable {
        let id = UUID()
        let pack: WordPack
        let fileName: String
    }
    @State private var incoming: Incoming?
    @State private var importError: String?
    @Namespace private var zoom
    @AppStorage(HomeTheme.storageKey) private var themeRaw = HomeTheme.standard.rawValue

    var body: some View {
        Group {
            if let settings = settingsRows.first {
                if settings.onboardingCompleted {
                    RootTabView()
                        .transition(.opacity)
                        #if DEBUG
                        .modifier(LevelResultPreview())
                        .overlay { if DebugGallery.wanted { DebugGallery() } }
                        #endif
                } else {
                    OnboardingView(settings: settings)
                        .transition(.opacity)
                }
            } else {
                Theme.pageBackground.ignoresSafeArea()
            }
        }
        .animation(.easeInOut(duration: 0.35), value: settingsRows.first?.onboardingCompleted)
        .environment(\.pickle, HomeTheme(storedValue: themeRaw).colors)
        .tint(HomeTheme(storedValue: themeRaw).colors.line)
        .task {
            _ = UserSettings.current(in: context)
        }
        .onOpenURL { url in
            if let link = PickleLink(url) {
                coordinator.open(link)
                return
            }
            guard url.isFileURL else { return }
            do {
                incoming = Incoming(pack: try PackParser.readFile(url), fileName: url.lastPathComponent)
            } catch { importError = error.localizedDescription }
        }
        .sheet(item: $incoming) { item in
            NavigationStack {
                PackPreviewView(initial: item.pack, sourceName: item.fileName, inputSource: "file")
                    .libraryDestinations(zoom: zoom)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("关闭") { incoming = nil }
                        }
                    }
            }
        }
        .alert("无法打开词集", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("好") { importError = nil }
        } message: { Text(importError ?? "") }
    }
}
