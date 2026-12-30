import SwiftUI
import Domain
import Styleguide

struct AudioBookVoiceSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: BookSpeechDraft
    private let appleVoices: [AppleSpeechVoice]
    private let onSave: (SpeechSelection) -> Void

    init(
        selection: SpeechSelection,
        language: BookLanguage,
        appleVoices: [AppleSpeechVoice],
        onSave: @escaping (SpeechSelection) -> Void
    ) {
        var draft = BookSpeechDraft(selection: selection, language: language)
        // A voice removed from the device is presented as the system default.
        if !appleVoices.contains(where: { $0.id == draft.appleVoiceID }) { draft.appleVoiceID = nil }
        _draft = State(initialValue: draft)
        self.appleVoices = appleVoices
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                providerSection
                switch draft.provider {
                case .apple: appleSection
                case .offline: offlineSection
                }
            }
            .navigationTitle("audioBook.speechSettings.title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel".localized) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.save".localized) {
                        onSave(draft.selection)
                        dismiss()
                    }
                }
            }
        }
        .presentationDragIndicator(.visible)
        .presentationDetents([.medium, .large])
    }

    private var providerSection: some View {
        Section("audioBook.speechSettings.provider".localized) {
            AppPicker(
                "audioBook.speechSettings.provider".localized,
                selection: $draft.provider,
                layout: .control
            ) {
                Text("audioBook.speechSettings.apple".localized).tag(SpeechProvider.apple)
                Text("audioBook.speechSettings.offline".localized).tag(SpeechProvider.offline)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }

    private var appleSection: some View {
        Section {
            AppPicker(
                "audioBook.speechSettings.voice".localized,
                selection: $draft.appleVoiceID,
                layout: .labeledRow
            ) {
                Text("audioBook.speechSettings.apple.default".localized).tag(String?.none)
                ForEach(appleVoices) { Text($0.name).tag(Optional($0.id)) }
            }
            .pickerStyle(.menu)
        } footer: {
            Text("audioBook.speechSettings.apple.footer".localized)
        }
    }

    private var offlineSection: some View {
        Section {
            AppPicker(
                "audioBook.speechSettings.model".localized,
                selection: $draft.offlineModel,
                layout: .labeledRow
            ) {
                ForEach(OfflineSpeechModel.models(for: draft.language), id: \.self) {
                    Text($0.localizedName).tag(Optional($0))
                }
            }
            .pickerStyle(.menu)
            AppPicker(
                "audioBook.speechSettings.voice".localized,
                selection: $draft.offlineVoice,
                layout: .labeledRow
            ) {
                ForEach(draft.offlineModel?.availableVoices ?? [], id: \.self) {
                    Text($0.displayName).tag(Optional($0))
                }
            }
            .pickerStyle(.menu)
        } footer: {
            Text(offlineFooter)
        }
    }

    private var offlineFooter: String {
        switch draft.language {
        case .vietnamese: "audioBook.speechSettings.offline.footer.vietnamese".localized
        case .english: "audioBook.speechSettings.offline.footer.english".localized
        }
    }
}
