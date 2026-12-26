//
//  SceneDetailView.swift
//  SnapLingo
//
//  点开一张照片：照片在最上面，存过的词用笔圈着，下面是名字、时间和这几个词。
//

import SwiftUI
import SwiftData

struct SceneDetailView: View {
    @Bindable var scan: Scan
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.pickle) private var pickle

    @State private var showingPicker = false
    @State private var renaming = false
    @State private var titleDraft = ""
    @State private var confirmingDelete = false
    @State private var deleteFailed = false
    @State private var showingOCRText = false
    @State private var showsRings = true
    @State private var selectedWordID: UUID?

    private var sortedWords: [VocabWord] {
        scan.words.sorted { $0.addedAt > $1.addedAt }
    }

    private var studyableCount: Int {
        let counts = scan.studyCounts()
        return counts.due + counts.new
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if scan.isVoice {
                    spoken
                } else {
                    photo
                }
                VStack(alignment: .leading, spacing: 0) {
                    header
                    wordsSection
                        .padding(.top, 12)
                    actions
                        .padding(.top, 22)
                    if !scan.ocrText.isEmpty, !scan.isVoice {
                        ocrSection
                            .padding(.top, 34)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 20)
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        // 照片一直顶到屏幕最上面，返回按钮浮在照片上
        .ignoresSafeArea(edges: scan.isVoice || scan.fullImage == nil ? [] : .top)
        .background(pickle.paper.ignoresSafeArea())
        .tint(pickle.ink)
        .navigationTitle(Text(verbatim: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("重命名", systemImage: "pencil") {
                        titleDraft = scan.title
                        renaming = true
                    }
                    Picker(selection: $scan.sceneRaw) {
                        ForEach(SceneType.allCases) { scene in
                            Label { Text(scene.displayName) } icon: { Image(scene.iconName) }.tag(scene.rawValue)
                        }
                    } label: {
                        Label("场景类型", systemImage: "tag")
                    }
                    .pickerStyle(.menu)
                    if !scan.isVoice, !scan.words.isEmpty {
                        Button(showsRings ? "隐藏照片上的单词标记" : "显示照片上的单词标记", systemImage: showsRings ? "eye.slash" : "eye") {
                            withAnimation(.snappy) {
                                showsRings.toggle()
                                selectedWordID = nil
                            }
                        }
                    }
                    Divider()
                    Button("删除场景", systemImage: "trash", role: .destructive) {
                        confirmingDelete = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("更多操作")
            }
        }
        .sheet(isPresented: $showingPicker) {
            NavigationStack {
                WordPickerView(existingScan: scan)
            }
        }
        .alert("删除失败，请重试。", isPresented: $deleteFailed) { Button("好") {} }
        .alert("重命名场景", isPresented: $renaming) {
            TextField("场景名称", text: $titleDraft)
            Button("取消", role: .cancel) {}
            Button("保存") {
                scan.title = titleDraft
                try? context.save()
            }
        }
        .confirmationDialog("删除这个场景？", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("删除场景", role: .destructive) {
                do {
                    try WordLibrary.delete(scan, context: context)
                    dismiss()
                } catch { deleteFailed = true }
            }
        } message: {
            if scan.isVoice {
                Text("只删除这次记录，单词与学习进度会保留。")
            } else {
                Text("只删除这次记录和照片，单词与学习进度会保留。")
            }
        }
    }

    // MARK: - 照片

    @ViewBuilder
    private var photo: some View {
        if let image = scan.fullImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .overlay {
                    if showsRings {
                        WordMarkLayer(scan: scan, selected: $selectedWordID)
                            .transition(.opacity)
                    }
                }
                .clipped()
        }
    }

    /// 说一说的场景没有照片：顶上放用户说的原话
    private var spoken: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("你说的", systemImage: "waveform")
                .font(.subheadline)
                .foregroundStyle(pickle.muted)
            Text(verbatim: "“\(scan.ocrText)”")
                .font(.title3.weight(.medium))
                .foregroundStyle(pickle.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(pickle.block, in: .rect(cornerRadius: 26, style: .continuous))
        .padding(.horizontal, 24)
        .padding(.top, 8)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            PickleTitle(text: PickleTitle.lastWordItalic(scan.displayTitle), style: .serif, size: 33, lines: 2)
                .foregroundStyle(pickle.ink)
            Text(verbatim: subtitle)
                .font(.callout)
                .foregroundStyle(pickle.muted)
        }
    }

    /// Ponsonby · 12月22日 9:12
    private var subtitle: String {
        [scan.neighborhood, scan.createdAt.formatted(.dateTime.month().day().weekday().hour().minute())]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private var actions: some View {
        HStack(spacing: 18) {
            if studyableCount > 0 {
                PicklePillButton(title: String(localized: "学这 \(studyableCount) 个词"), symbol: nil) {
                    coordinator.startStudy(.scan(scan.id))
                }
                Spacer(minLength: 0)
            }
            if !(scan.candidates.isEmpty && scan.tokens.isEmpty) {
                Button { showingPicker = true } label: {
                    Label("photo.circleMore", systemImage: "plus")
                        .font(.headline)
                        .foregroundStyle(pickle.ink)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 单词

    @ViewBuilder
    private var wordsSection: some View {
        if scan.words.isEmpty {
            Text("还没有从这个场景保存单词。")
                .font(.callout)
                .foregroundStyle(pickle.muted)
                .padding(.top, 8)
        } else {
            VStack(spacing: 0) {
                ForEach(sortedWords) { word in
                    HStack(spacing: 4) {
                        NavigationLink(value: word) {
                            WordRow(word: word, showsScene: false)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        PickleSpeakButton(text: word.word)
                            .padding(.trailing, -10)
                    }
                    .padding(.vertical, 12)
                    Rectangle().fill(pickle.block).frame(height: 1)
                }
            }
        }
    }

    private var ocrSection: some View {
        DisclosureGroup(isExpanded: $showingOCRText) {
            Text(scan.ocrText)
                .font(.footnote)
                .foregroundStyle(pickle.muted)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
        } label: {
            Text("识别出的文字")
                .font(.subheadline)
                .foregroundStyle(pickle.muted)
                .frame(minHeight: 44)
        }
        .tint(pickle.muted)
    }
}

/// 在原图上用笔圈出保存的词。点一下弹出释义，再点释义进入单词详情
private struct WordMarkLayer: View {
    var scan: Scan
    @Binding var selected: UUID?

    var body: some View {
        GeometryReader { proxy in
            let spots = WordCrops.spots(for: scan, limit: 60)
            ZStack(alignment: .topLeading) {
                // 点照片空白处收起释义
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture { withAnimation(.snappy) { selected = nil } }

                ForEach(spots) { spot in
                    let rect = frame(of: spot.rect, in: proxy.size)
                    // 字小的地方线也细一点，不把旁边的字盖住
                    WordRing(lineWidth: min(2.6, max(1.4, rect.height * 0.08)) + (selected == spot.id ? 0.8 : 0), onPhoto: true)
                        .frame(width: rect.width, height: rect.height)
                        .padding(4)
                        .contentShape(.rect)
                        .onTapGesture {
                            withAnimation(.snappy) { selected = selected == spot.id ? nil : spot.id }
                        }
                        .position(x: rect.midX, y: rect.midY)
                        .accessibilityLabel(spot.word.word)
                        .accessibilityAddTraits(.isButton)
                }

                if let id = selected, let spot = spots.first(where: { $0.id == id }) {
                    let rect = frame(of: spot.rect, in: proxy.size)
                    NavigationLink(value: spot.word) {
                        WordSticker(word: spot.word.word, gloss: HomeView.shortGloss(spot.word.gloss) ?? "", highlighted: true)
                    }
                    .buttonStyle(.pressable)
                    .position(
                        x: min(max(rect.midX, 80), proxy.size.width - 80),
                        y: rect.minY - 24 < 110 ? rect.maxY + 24 : rect.minY - 24
                    )
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                    .accessibilityHint("查看这个词")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    /// 归一化坐标 → 视图坐标，四周稍微放大一点
    private func frame(of rect: CGRect, in size: CGSize) -> CGRect {
        CGRect(x: rect.minX * size.width, y: rect.minY * size.height, width: rect.width * size.width, height: rect.height * size.height)
            .insetBy(dx: -7, dy: -5)
    }
}
