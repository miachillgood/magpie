import SwiftUI
import UIKit

struct CandidateSpellingEditor: View {
    let candidate: WordCandidate
    let occupied: Set<String>
    let onSave: (WordCandidate) -> Void
    @State private var spelling: String
    @Environment(\.dismiss) private var dismiss

    init(candidate: WordCandidate, occupied: Set<String>, onSave: @escaping (WordCandidate) -> Void) {
        self.candidate = candidate
        self.occupied = occupied
        self.onSave = onSave
        _spelling = State(initialValue: candidate.displayWord)
    }

    var body: some View {
        let corrected = candidate.correctingSpelling(to: spelling, occupied: occupied)
        let key = spelling.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").normalizedWordKey
        NavigationStack {
            Form {
                Section {
                    TextField("单词或短语", text: $spelling)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    if occupied.contains(key) {
                        Text("这个词已存在")
                    }
                }
            }
            .navigationTitle("修改拼写")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        guard let corrected else { return }
                        onSave(corrected)
                        dismiss()
                    }
                    .disabled(corrected == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct CandidateMeaningView: View {
    let candidate: WordCandidate
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if candidate.gloss.isEmpty {
            SystemDictionary(term: candidate.displayWord)
        } else {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.md) {
                        HStack {
                            Text(candidate.displayWord).font(.title.bold())
                            Button { SpeechService.shared.speak(candidate.displayWord) } label: {
                                Label("听发音", systemImage: "speaker.wave.2").labelStyle(.iconOnly)
                            }
                        }
                        Text(candidate.gloss).font(.title3)
                        if let example = candidate.sampleExample { Text(example) }
                        if let translation = candidate.sampleTranslation { Text(translation).foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Spacing.lg)
                    .textSelection(.enabled)
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

private struct SystemDictionary: UIViewControllerRepresentable {
    let term: String

    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController {
        UIReferenceLibraryViewController(term: term)
    }

    func updateUIViewController(_ controller: UIReferenceLibraryViewController, context: Context) {}
}
