//
//  LanguageStep.swift
//  SnapLingo
//
//  母语：标题跟着选中的语言一起变。默认按手机的语言选好，对的话直接点继续。
//

import SwiftUI

struct LanguageStep: View {
    @Binding var selection: NativeLanguage
    var onContinue: () -> Void

    @Environment(\.pickle) private var pickle
    @Namespace private var marker

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PickleTitle(text: title)
                    .foregroundStyle(pickle.ink)
                    .contentTransition(.opacity)
                    .id(selection)
                    .transition(.opacity)

                Text("language.note", tableName: nil, comment: "Small note under the \"I speak ...\" title on a welcome page")
                    .font(.callout)
                    .foregroundStyle(pickle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(NativeLanguage.allCases) { language in
                        row(language)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 18)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .pickleBottomBar(over: pickle.paper) {
            PickleBottomButton(title: String(localized: "继续"), action: onContinue)
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var title: String {
        String(localized: "language.title", defaultValue: "我说**\(selection.endonym)**", comment: "Title of the native language page, like \"I speak English\"; the argument is a language name in that language. The part inside ** ** is handwritten")
    }

    private func row(_ language: NativeLanguage) -> some View {
        let isOn = selection == language
        return Button {
            withAnimation(.snappy(duration: 0.28)) { selection = language }
        } label: {
            Text(verbatim: language.endonym)
                .font(.title2.weight(isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? pickle.onAccent : pickle.muted)
                .marked(isOn, color: pickle.accent, in: marker)
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}
