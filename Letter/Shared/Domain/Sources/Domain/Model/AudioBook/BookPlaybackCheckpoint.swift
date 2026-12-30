import Foundation
import Utility

public struct BookPlaybackCheckpoint: Codable, Sendable, Equatable {
    public let position: BookReadingPosition
    public let furthestPosition: BookReadingPosition?
    public let rateMultiplier: Double
    /// Nil until the user chooses a voice for this book.
    public let speechSelection: SpeechSelection?

    public init(
        position: BookReadingPosition,
        rateMultiplier: Double,
        furthestPosition: BookReadingPosition? = nil,
        speechSelection: SpeechSelection? = nil
    ) {
        self.position = position
        self.furthestPosition = furthestPosition
        self.rateMultiplier = rateMultiplier
        self.speechSelection = speechSelection
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        position = try container.decode(BookReadingPosition.self, forKey: .position)
        furthestPosition = try container.decodeIfPresent(BookReadingPosition.self, forKey: .furthestPosition)
        rateMultiplier = try container.decode(Double.self, forKey: .rateMultiplier)
        // An unknown voice or model must not discard the saved reading position.
        speechSelection = try? container.decodeIfPresent(SpeechSelection.self, forKey: .speechSelection)
    }
}
