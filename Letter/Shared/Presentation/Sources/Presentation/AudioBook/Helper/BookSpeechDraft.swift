import Domain

/// Unsaved voice form values for one book; only options for its language are representable.
struct BookSpeechDraft: Equatable {
    let language: BookLanguage
    var provider: SpeechProvider
    var appleVoiceID: String?
    var offlineVoice: OfflineSpeechVoice?
    var offlineModel: OfflineSpeechModel? {
        didSet {
            if offlineModel != oldValue { offlineVoice = offlineModel?.defaultVoice }
        }
    }

    init(selection: SpeechSelection, language: BookLanguage) {
        self.language = language
        switch selection {
        case .apple(let voiceID):
            provider = .apple
            appleVoiceID = voiceID
            offlineModel = OfflineSpeechModel.resolve(nil, for: language)
            offlineVoice = offlineModel?.defaultVoice
        case .offline(let model, let voice):
            provider = .offline
            offlineModel = OfflineSpeechModel.resolve(model, for: language)
            offlineVoice = voice ?? offlineModel?.defaultVoice
        }
    }

    var selection: SpeechSelection {
        guard provider == .offline, let offlineModel else { return .apple(voiceID: appleVoiceID) }
        return .offline(model: offlineModel, voice: offlineVoice)
    }
}
