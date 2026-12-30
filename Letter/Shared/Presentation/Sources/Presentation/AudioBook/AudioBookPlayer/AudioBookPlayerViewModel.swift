import Foundation
import Observation
import Domain
import Utility
import Styleguide

public struct ActiveAudioBookPlayback: Equatable, Sendable {
    public let bookID: UUID
    public let bookTitle: String
    public let chapterID: UUID
    public let chapterTitle: String
    public let chapterCharacterCount: Int

    init(book: Book, chapter: BookChapter) {
        bookID = book.id
        bookTitle = book.title
        chapterID = chapter.id
        chapterTitle = chapter.displayTitle
        chapterCharacterCount = chapter.characterCount
    }
}

@Observable
@MainActor
public final class AudioBookPlayerViewModel {
    private let useCase: any AudioBookPlayerUseCase
    private let appleVoiceCatalog: any AppleSpeechVoiceCatalogRepository
    private var state: AudioBookPlayerState

    public private(set) var toastMessage: ToastMessage?
    @ObservationIgnored public var onBookChanged: ((Book) -> Void)?

    public init(
        useCase: any AudioBookPlayerUseCase,
        appleVoiceCatalog: any AppleSpeechVoiceCatalogRepository
    ) {
        self.useCase = useCase
        self.appleVoiceCatalog = appleVoiceCatalog
        state = useCase.state
        useCase.onStateChanged = { [weak self] state in
            self?.state = state
            if let bookID = state.activeBookID,
               let book = state.books.first(where: { $0.id == bookID }) {
                self?.onBookChanged?(book)
            }
        }
        useCase.onFailure = { [weak self] failure in
            self?.show(failure)
        }
    }

    public var currentCharacterOffset: Int { state.currentCharacterOffset }
    public func openPosition(bookID: UUID, position: BookReadingPosition) {
        useCase.openPosition(bookID: bookID, position: position)
    }
    public var readingRate: Double { state.readingRate }
    public func readingRate(for bookID: UUID) -> Double {
        state.activeBookID == bookID ? state.readingRate : state.savedReadingRates[bookID] ?? 1
    }
    public var automaticallyPlaysNextChapter: Bool {
        get { state.automaticallyPlaysNextChapter }
        set { useCase.setAutomaticallyPlaysNextChapter(newValue) }
    }
    public var activeBookID: UUID? { state.activeBookID }
    public var activeChapterID: UUID? { state.activeChapterID }
    public var playbackProgress: Double { state.playbackProgress }
    public var isPlaying: Bool { state.isPlaying }
    public var isPaused: Bool { state.isPaused }
    public var canMoveToPreviousChapter: Bool { useCase.canMoveToPreviousChapter }
    public var canMoveToNextChapter: Bool { useCase.canMoveToNextChapter }

    public func latestPlayback(for bookID: UUID) -> ActiveAudioBookPlayback? {
        guard let book = book(id: bookID) else { return nil }
        let chapterID: UUID?
        if state.activeBookID == bookID && (state.isPlaying || state.isPaused) {
            chapterID = state.activeChapterID
        } else {
            chapterID = book.lastPosition?.chapterID
        }
        guard let chapter = book.chapters.first(where: { $0.id == chapterID }) else { return nil }
        return ActiveAudioBookPlayback(book: book, chapter: chapter)
    }

    public func synchronizeLibrary() { useCase.synchronizeLibrary() }
    public func resetBook(id: UUID) throws { try useCase.resetBook(id: id) }
    public func openChapterForViewing(bookID: UUID, chapterID: UUID) {
        useCase.openChapterForViewing(bookID: bookID, chapterID: chapterID)
    }
    public func togglePlayback(bookID: UUID, chapterID: UUID) {
        useCase.togglePlayback(bookID: bookID, chapterID: chapterID)
    }
    public func togglePlayback() { useCase.togglePlayback() }
    public func persistPlaybackCheckpoint() { useCase.persistPlaybackCheckpoint() }
    public func seek(to fraction: Double) { useCase.seek(to: fraction) }
    public func skip(seconds: TimeInterval) { useCase.skip(seconds: seconds) }
    public func setReadingRate(_ rate: Double) { useCase.setReadingRate(rate) }
    public func speechSelection(for book: Book) -> SpeechSelection {
        // Read the observed state first so SwiftUI refreshes when the voice changes.
        state.savedSpeechSelections[book.id] ?? useCase.speechSelection(for: book)
    }
    public func setSpeechSelection(_ selection: SpeechSelection) {
        useCase.setSpeechSelection(selection)
    }
    public func availableAppleVoices(for language: BookLanguage) -> [AppleSpeechVoice] {
        appleVoiceCatalog.availableVoices(for: language)
    }
    public func moveToPreviousChapter() { useCase.moveToPreviousChapter() }
    public func moveToNextChapter() { useCase.moveToNextChapter() }
    public func isActive(bookID: UUID, chapterID: UUID) -> Bool {
        useCase.isActive(bookID: bookID, chapterID: chapterID)
    }
    public func playbackProgress(for book: Book, chapter: BookChapter) -> Double {
        useCase.playbackProgress(for: book, chapter: chapter)
    }

#if DEBUG
    @discardableResult
    public func startDebugPlaybackForFirstAvailableBook(rate: Double) -> Bool {
        useCase.synchronizeLibrary()
        guard let book = state.books.first(where: { !$0.chapters.isEmpty }),
              let chapter = book.chapters.first(where: { !$0.content.isEmpty }) else {
            return false
        }
        useCase.togglePlayback(bookID: book.id, chapterID: chapter.id)
        useCase.setReadingRate(rate)
        return true
    }
#endif

    public func book(id: UUID) -> Book? {
        state.books.first { $0.id == id }
    }

    private func show(_ failure: AudioBookPlayerFailure) {
        let message: String
        let type: ToastType
        switch failure {
        case .library:
            message = "audioBook.error.library".localized
            type = .failure
        case .emptyChapter:
            message = "audioBook.error.empty".localized
            type = .failure
        case .checkpoint:
            message = "audioBook.error.checkpoint".localized
            type = .failure
        case .speech(let failure):
            switch failure {
            case .offlineUnavailable:
                message = "audioBook.error.offlineFallback".localized
            case .unavailable:
                message = "audioBook.error.speechProvider".localized
            }
            type = failure == .unavailable ? .failure : .warning
        }
        toastMessage = ToastMessage(text: message, type: type)
    }
}
