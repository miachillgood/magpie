//
//  ProfileHeader.swift
//  SnapLingo
//
//  「我的」顶部：头像（点一下换）、名字（点一下改）。
//

import PhotosUI
import SwiftData
import SwiftUI

struct ProfileHeader: View {
    var settings: UserSettings
    var onAvatar: () -> Void
    var onName: () -> Void

    @Environment(\.pickle) private var pickle

    var body: some View {
        HStack(spacing: 16) {
            Button(action: onAvatar) {
                AvatarView(settings: settings, size: 84)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("更换头像")

            VStack(alignment: .leading, spacing: 2) {
                Button(action: onName) {
                    HStack(spacing: 8) {
                        if settings.nickname.isEmpty {
                            Text("给自己起个名字").font(.title3.weight(.bold))
                        } else {
                            Text(verbatim: settings.nickname).font(.largeTitle.weight(.bold)).kerning(-1)
                        }
                        Image(systemName: "pencil")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(pickle.muted)
                    }
                    .foregroundStyle(pickle.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("修改昵称")
                Text("me.local", comment: "Me page, under the name: words and photos are saved on this phone only")
                    .font(.subheadline)
                    .foregroundStyle(pickle.muted)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 头像

/// 头像：有照片显示照片，没有就是一块橙色加名字的第一个字（没有名字显示 ?）
struct AvatarView: View {
    var settings: UserSettings
    var size: CGFloat
    @Environment(\.pickle) private var pickle

    var body: some View {
        face.frame(width: size, height: size)
    }

    @ViewBuilder
    private var face: some View {
        if let data = settings.avatarData, let image = ImageCache.shared.image(for: "avatar-\(data.count)-\(data.hashValue)", data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(.circle)
        } else {
            ZStack {
                PickleDrawing(name: "PickleBlob").foregroundStyle(pickle.accent)
                Text(AvatarView.initial(of: settings.nickname))
                    .font(PickleFont.roman(for: AvatarView.initial(of: settings.nickname), size: size * 0.48))
                    .foregroundStyle(pickle.onAccent)
            }
        }
    }

    /// 昵称的第一个字（中日韩取第一个字，拉丁文字取首字母大写）
    static func initial(of name: String) -> String {
        guard let first = name.trimmingCharacters(in: .whitespacesAndNewlines).first else { return "?" }
        return String(first).uppercased()
    }
}

// MARK: - 换头像

struct AvatarPickerSheet: View {
    var settings: UserSettings

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pickle) private var pickle
    @State private var photoItem: PhotosPickerItem?
    @State private var showingCamera = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("更换头像")
                .font(.title3.weight(.bold))
                .foregroundStyle(pickle.ink)
                .padding(.bottom, 6)

            PhotosPicker(selection: $photoItem, matching: .images) {
                optionLabel(Image(systemName: "photo"), "从相册选一张")
            }
            .buttonStyle(.pressable)

            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button { showingCamera = true } label: {
                    optionLabel(Image(systemName: "camera"), "拍一张")
                }
                .buttonStyle(.pressable)
            }

            Button {
                settings.avatarData = nil
                try? context.save()
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    Text(AvatarView.initial(of: settings.nickname))
                        .font(.brand(12))
                        .frame(width: 24, height: 24)
                        .foregroundStyle(pickle.onAccent)
                        .background(pickle.accent, in: .circle)
                    Text("用名字首字母")
                        .font(.callout.weight(.semibold))
                    Spacer()
                }
                .foregroundStyle(pickle.ink)
                .padding(.horizontal, 16)
                .frame(height: 56)
                .background(pickle.card, in: .rect(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.pressable)

            Text("头像只存在这台手机上")
                .font(.caption)
                .foregroundStyle(pickle.muted)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(pickle.paper)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    save(image)
                }
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            SystemCameraPicker { image in
                showingCamera = false
                if let image { save(image) }
            }
            .ignoresSafeArea()
        }
    }

    private func optionLabel(_ icon: Image, _ title: LocalizedStringKey) -> some View {
        HStack(spacing: 12) {
            icon
                .font(.headline.weight(.medium))
                .frame(width: 24)
            Text(title)
                .font(.callout.weight(.semibold))
            Spacer()
        }
        .foregroundStyle(pickle.ink)
        .padding(.horizontal, 16)
        .frame(height: 56)
        .background(pickle.card, in: .rect(cornerRadius: 18, style: .continuous))
    }

    /// 裁成正方形、缩到 512 再保存
    private func save(_ image: UIImage) {
        let side = min(image.size.width, image.size.height)
        let crop = CGRect(x: (image.size.width - side) / 2, y: (image.size.height - side) / 2, width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let square = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512), format: format).image { _ in
            image.draw(in: CGRect(x: -crop.minX * 512 / side, y: -crop.minY * 512 / side, width: image.size.width * 512 / side, height: image.size.height * 512 / side))
        }
        settings.avatarData = square.jpegData(compressionQuality: 0.85)
        try? context.save()
        dismiss()
    }
}
