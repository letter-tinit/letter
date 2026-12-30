import Foundation

public enum SpeechSelection: Codable, Sendable, Equatable {
    case apple(voiceID: String?)
    case offline(model: OfflineSpeechModel, voice: OfflineSpeechVoice?)

    /// Returns a selection usable for the language, or nil when it belongs to another language.
    public func resolved(for language: BookLanguage) -> SpeechSelection? {
        switch self {
        case .apple:
            return self
        case .offline(let model, let voice):
            guard model.language == language else { return nil }
            let supportedVoice = voice.flatMap { model.availableVoices.contains($0) ? $0 : nil }
            return .offline(model: model, voice: supportedVoice ?? model.defaultVoice)
        }
    }
}
