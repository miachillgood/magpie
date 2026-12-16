import SwiftUI

struct PublicPacksView: View {
    @State private var packs: [WordPack] = []
    @State private var loading = false
    @State private var message: String?

    var body: some View {
        List {
            if loading { ProgressView() }
            if let message {
                Text(message)
                Button("重试") { Task { await refresh() } }
            } else if packs.isEmpty && !loading {
                Text("暂无公开词集")
            }
            ForEach(Array(packs.enumerated()), id: \.offset) { _, pack in
                NavigationLink {
                    PackPreviewView(initial: pack, inputSource: "catalog")
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(pack.title).font(.headline)
                        if !pack.summary.isEmpty { Text(pack.summary) }
                        Text("\(pack.words.count) 个词").font(.caption).foregroundStyle(.secondary)
                        if !pack.author.isEmpty { Text(pack.author).font(.caption) }
                    }
                }
            }
        }
        .navigationTitle("公开词集")
        .task { await refresh() }
        .refreshable { await refresh() }
    }

    private func refresh() async {
        guard !loading else { return }
        loading = true
        message = nil
        defer { loading = false }
        do { packs = try await PackCloud.shared.catalog() }
        catch {
            guard !Task.isCancelled else { return }
            packs = []
            message = String(localized: "分享服务暂时不可用，请稍后重试。")
        }
    }
}

struct SharingSettingsView: View {
    private let cloud = PackCloud.shared
    @State private var address = ""
    @State private var invitation = ""
    @State private var message: String?

    var body: some View {
        Form {
            if let origin = cloud.origin {
                Section {
                    Text(verbatim: origin.absoluteString)
                    Button("关闭在线分享", role: .destructive) {
                        do {
                            try cloud.disable()
                            message = nil
                        } catch { message = error.localizedDescription }
                    }.disabled(cloud.busy)
                } footer: {
                    Text("关闭会移除邀请码，已发布的链接仍然有效。请单独撤销链接。")
                }
                PublishedLinksView()
            } else {
                Section {
                    Label("在线分享已关闭", systemImage: "link")
                    TextField("HTTPS 服务地址", text: $address)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("发布邀请码（可选）", text: $invitation)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("启用在线分享") {
                        do {
                            try cloud.enable(address: address, invitation: invitation)
                            invitation = ""
                            message = nil
                        } catch { message = error.localizedDescription }
                    }
                    .disabled(SnapLingoApp.isDemoPreview || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text("文件分享无需设置。只填写可信的服务地址即可浏览公开词集，发布需要邀请码。")
                }
            }
            if let message { Text(message) }
        }
        .navigationTitle("在线分享")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PublishPackView: View {
    let pack: WordPack
    private let cloud = PackCloud.shared
    @State private var visibility: PackVisibility = .unlisted
    @State private var summary = ""
    @State private var author = ""
    @State private var message: String?
    @State private var confirming = false
    @State private var created: PublishedPack?

    var body: some View {
        Form {
            if let created {
                Section {
                    Text(created.title)
                    ShareLink(item: created.url) {
                        Label("分享链接", systemImage: "square.and.arrow.up")
                    }
                    NavigationLink("管理分享链接") { SharingSettingsView() }
                }
                .onAppear {
                    if (try? cloud.published().contains(where: { $0.id == created.id })) != true {
                        self.created = nil
                    }
                }
            } else if let origin = cloud.origin {
                Section {
                    Text(pack.title).font(.headline)
                    Text("\(pack.words.count) 个词 · 分享释义与例句，不包含照片、地点或复习进度。")
                    TextField("简介（可选）", text: $summary, axis: .vertical)
                    TextField("署名（可选）", text: $author)
                    Picker("可见范围", selection: $visibility) {
                        Text("仅凭链接访问").tag(PackVisibility.unlisted)
                        Text("申请公开").tag(PackVisibility.listed)
                    }
                } footer: {
                    Text("任何拿到链接的人都能阅读和下载。申请公开的词集审核通过后还会显示在公开目录中。")
                }
                Section {
                    Text(verbatim: origin.absoluteString)
                    Button("创建分享链接") { confirming = true }
                    if cloud.busy { ProgressView() }
                }
                Section {
                    ForEach(pack.words.indices, id: \.self) { index in
                        let word = pack.words[index]
                        VStack(alignment: .leading, spacing: 4) {
                            Text(word.word).font(.headline)
                            let fields = [word.partOfSpeech, word.meaning, word.example, word.translation]
                            ForEach(fields.indices, id: \.self) { i in
                                let field = fields[i]
                                if !field.isEmpty { Text(field).font(.subheadline) }
                            }
                        }
                    }
                }
            }
            if let message { Text(message) }
        }
        .disabled(cloud.busy)
        .navigationTitle("创建分享链接")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("确认上传词集？", isPresented: $confirming, titleVisibility: .visible) {
            Button("确认上传") { publish() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("请先检查词集名称、署名、释义和例句中是否有私人信息。")
        }
    }

    private func publish() {
        var upload = pack
        upload.summary = summary
        upload.author = author
        message = nil
        Task {
            do { created = try await cloud.publish(upload, visibility: visibility) }
            catch { message = error.localizedDescription }
        }
    }
}

private struct PublishedLinksView: View {
    private let cloud = PackCloud.shared
    @State private var links: [PublishedPack] = []
    @State private var message: String?
    @State private var revoking: PublishedPack?

    var body: some View {
        Section {
            if links.isEmpty && message == nil { Text("暂无分享链接") }
            ForEach(links) { item in
                VStack(alignment: .leading, spacing: 8) {
                    Text(item.title).font(.headline)
                    Text(item.visibility == .listed ? LocalizedStringKey("申请公开") : LocalizedStringKey("仅凭链接访问")).font(.caption)
                    HStack {
                        ShareLink(item: item.url) { Label("分享链接", systemImage: "square.and.arrow.up") }
                        Spacer()
                        Button("撤销链接", role: .destructive) { revoking = item }
                    }.buttonStyle(.borderless)
                }
            }
            if let message { Text(message) }
        } header: {
            Text("管理分享链接")
        } footer: {
            Text("撤销后无法再通过链接访问，已下载的副本不会删除。")
        }
        .disabled(cloud.busy)
        .onAppear { reload() }
        .confirmationDialog("撤销这个链接？", isPresented: Binding(
            get: { revoking != nil }, set: { if !$0 { revoking = nil } }
        ), titleVisibility: .visible, presenting: revoking) { item in
            Button("撤销链接", role: .destructive) {
                Task {
                    do {
                        try await cloud.revoke(item)
                        reload()
                    } catch { message = error.localizedDescription }
                }
            }
        } message: { item in Text(item.title) }
    }

    private func reload() {
        do {
            links = try cloud.published().reversed()
            message = nil
        } catch { message = error.localizedDescription }
    }
}
