import SwiftUI
import Domain
import Styleguide

struct AudioBookVoiceRow: View {
    @Environment(AudioBookPlayerViewModel.self) private var viewModel
    let book: Book
    let isEnabled: Bool
    @State private var isSheetPresented = false
    @State private var appleVoiceName: String?

    var body: some View {
        let selection = viewModel.speechSelection(for: book)
        Button { isSheetPresented = true } label: {
            HStack {
                Text("audioBook.speechSettings.title".localized)
                Spacer(minLength: 16)
                Text(voiceName(for: selection))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .customFont(.caption)
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityIdentifier("audioBook.voice")
        .onChange(of: selection, initial: true) { _, selection in
            appleVoiceName = installedVoiceName(for: selection)
        }
        .sheet(isPresented: $isSheetPresented) {
            AudioBookVoiceSettingsSheet(
                selection: selection,
                language: book.language,
                appleVoices: viewModel.availableAppleVoices(for: book.language),
                onSave: viewModel.setSpeechSelection
            )
        }
    }

    private func voiceName(for selection: SpeechSelection) -> String {
        switch selection {
        case .apple:
            appleVoiceName ?? "audioBook.speechSettings.apple.default".localized
        case .offline(let model, let voice):
            voice?.displayName ?? model.localizedName
        }
    }

    private func installedVoiceName(for selection: SpeechSelection) -> String? {
        guard case .apple(let voiceID?) = selection else { return nil }
        return viewModel.availableAppleVoices(for: book.language).first { $0.id == voiceID }?.name
    }
}
