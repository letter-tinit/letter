import Domain
import Utility

extension OfflineSpeechModel {
    var localizedName: String {
        switch self {
        case .vieNeuV3Turbo:
            "audioBook.speechSettings.offline.vieNeu".localized
        case .vieNeuV3Nano:
            "audioBook.speechSettings.offline.vieNeuNano".localized
        case .kokoro82M:
            "audioBook.speechSettings.offline.kokoro".localized
        }
    }
}

extension OfflineSpeechVoice {
    var displayName: String {
        switch self {
        case .kokoroHeart: "Heart"
        case .kokoroMichael: "Michael"
        default: rawValue
        }
    }
}
