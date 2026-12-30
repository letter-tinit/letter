import Foundation

public enum AudioBookPlayerFailure: Sendable {
    case library
    case emptyChapter
    case checkpoint
    case speech(SpeechPlaybackFailure)
}

@MainActor
public protocol AudioBookPlaybackRateProviding: AnyObject {
    var readingRate: Double { get }
}

@MainActor
public protocol AudioBookPlayerUseCase: AudioBookPlaybackRateProviding {
    var state: AudioBookPlayerState { get }
    var onStateChanged: ((AudioBookPlayerState) -> Void)? { get set }
    var onFailure: ((AudioBookPlayerFailure) -> Void)? { get set }
    var canMoveToPreviousChapter: Bool { get }
    var canMoveToNextChapter: Bool { get }

    func synchronizeLibrary()
    func resetBook(id: UUID) throws
    func openChapterForViewing(bookID: UUID, chapterID: UUID)
    func togglePlayback(bookID: UUID, chapterID: UUID)
    func togglePlayback()
    func persistPlaybackCheckpoint()
    func openPosition(bookID: UUID, position: BookReadingPosition)
    func seek(to fraction: Double)
    func skip(seconds: TimeInterval)
    func setReadingRate(_ rate: Double)
    /// Saves the voice for the active book, continuing playback from the current position.
    func setSpeechSelection(_ selection: SpeechSelection)
    func speechSelection(for book: Book) -> SpeechSelection
    func setAutomaticallyPlaysNextChapter(_ enabled: Bool)
    func moveToPreviousChapter()
    func moveToNextChapter()
    func isActive(bookID: UUID, chapterID: UUID) -> Bool
    func playbackProgress(for book: Book, chapter: BookChapter) -> Double
}

public struct AudioBookPlayerState: Sendable {
    public var books: [Book] = []
    public var readingRate = 1.0
    public var savedReadingRates: [UUID: Double] = [:]
    public var savedSpeechSelections: [UUID: SpeechSelection] = [:]
    public var automaticallyPlaysNextChapter = true
    public var activeBookID: UUID?
    public var activeChapterID: UUID?
    public var currentCharacterOffset = 0
    public var playbackProgress = 0.0
    public var isPlaying = false
    public var isPaused = false

    public init() {}
}

@MainActor
public final class ImpAudioBookPlayerUseCase: AudioBookPlayerUseCase {
    private let libraryUseCase: any AudioBookUseCase
    private let playbackUseCase: any AudioBookPlaybackUseCase
    private let checkpointUseCase: any PlaybackCheckpointUseCase
    private var requiresRestartOnResume = false

    public private(set) var state = AudioBookPlayerState() {
        didSet { onStateChanged?(state) }
    }
    public var onStateChanged: ((AudioBookPlayerState) -> Void)?
    public var onFailure: ((AudioBookPlayerFailure) -> Void)?
    public var readingRate: Double { state.readingRate }

    public init(
        libraryUseCase: any AudioBookUseCase,
        playbackUseCase: any AudioBookPlaybackUseCase,
        checkpointUseCase: any PlaybackCheckpointUseCase
    ) {
        self.libraryUseCase = libraryUseCase
        self.playbackUseCase = playbackUseCase
        self.checkpointUseCase = checkpointUseCase
        bindPlaybackEvents()
        reloadBooks()
    }

    private func reloadBooks() {
        do {
            state.books = try libraryUseCase.loadBooks()
            try restorePlaybackSettings(for: state.books)
        } catch {
            onFailure?(.library)
        }
    }

    public func resetBook(id: UUID) throws {
        if state.activeBookID == id {
            stop()
            state.activeBookID = nil
            state.activeChapterID = nil
            state.currentCharacterOffset = 0
            state.playbackProgress = 0
            state.readingRate = 1
        }
        try libraryUseCase.resetBook(id: id)
        state.savedReadingRates[id] = 1
        state.savedSpeechSelections[id] = nil
        synchronizeLibrary()
    }

    public func synchronizeLibrary() {
        do {
            let books = try libraryUseCase.loadBooks()
            if let activeBookID = state.activeBookID,
               !books.contains(where: { $0.id == activeBookID }) {
                state.activeBookID = nil
                state.activeChapterID = nil
                state.currentCharacterOffset = 0
                state.playbackProgress = 0
                playbackUseCase.stop()
                requiresRestartOnResume = false
            }
            state.books = books
            try restorePlaybackSettings(for: books)
        } catch {
            onFailure?(.library)
        }
    }

    private func restorePlaybackSettings(for books: [Book]) throws {
        var rates: [UUID: Double] = [:]
        var selections: [UUID: SpeechSelection] = [:]
        for book in books {
            rates[book.id] = try checkpointUseCase.savedReadingRate(for: book.id)
            selections[book.id] = try checkpointUseCase.savedSpeechSelection(for: book)
        }
        if let activeBookID = state.activeBookID {
            rates[activeBookID] = state.readingRate
            selections[activeBookID] = state.savedSpeechSelections[activeBookID]
        }
        state.savedReadingRates = rates
        state.savedSpeechSelections = selections
    }

    private func book(id: UUID) -> Book? {
        state.books.first { $0.id == id }
    }

    private func prepareChapter(bookID: UUID, chapterID: UUID) {
        guard state.activeBookID != bookID || state.activeChapterID != chapterID,
              let book = book(id: bookID),
              let chapter = book.chapters.first(where: { $0.id == chapterID }) else { return }
        let recordsNewSelection = book.lastPosition?.chapterID != chapterID
        persistActivePosition(force: true)
        playbackUseCase.stop()
        state.readingRate = state.savedReadingRates[bookID] ?? 1
        state.activeBookID = bookID
        state.activeChapterID = chapterID
        let savedOffset = checkpointUseCase.savedOffset(for: chapterID, in: book)
        updateProgress(chapter: chapter, offset: savedOffset, recordsCheckpoint: false)
        if recordsNewSelection { persistActivePosition(force: true) }
        state.isPlaying = false
        state.isPaused = false
        requiresRestartOnResume = false
        updateChapterNavigationAvailability()
    }

    /// Opens a chapter for reading without replacing an active audio session.
    public func openChapterForViewing(bookID: UUID, chapterID: UUID) {
        guard !state.isPlaying && !state.isPaused else { return }
        prepareChapter(bookID: bookID, chapterID: chapterID)
    }

    /// The explicit play action is the only action that may replace another chapter's audio.
    public func togglePlayback(bookID: UUID, chapterID: UUID) {
        if state.activeBookID != bookID || state.activeChapterID != chapterID {
            prepareChapter(bookID: bookID, chapterID: chapterID)
        }
        togglePlayback()
    }

    public func isActive(bookID: UUID, chapterID: UUID) -> Bool {
        state.activeBookID == bookID && state.activeChapterID == chapterID
    }

    public func playbackProgress(for book: Book, chapter: BookChapter) -> Double {
        guard !isActive(bookID: book.id, chapterID: chapter.id) else {
            return state.playbackProgress
        }
        let offset = checkpointUseCase.savedOffset(for: chapter.id, in: book)
        return chapter.characterCount == 0
            ? 0
            : Double(offset) / Double(chapter.characterCount)
    }

    private func play() {
        guard let context = activeContext else { return }
        do {
            try playbackUseCase.play(
                bookTitle: context.book.title,
                chapter: BookChapter(
                    id: context.chapter.id,
                    title: context.chapter.title,
                    content: context.chapter.content,
                    index: context.chapter.index,
                    groupTitle: context.chapter.groupTitle,
                    role: context.chapter.role
                ),
                from: state.currentCharacterOffset,
                rate: state.readingRate,
                language: context.book.language,
                speechSelection: state.savedSpeechSelections[context.book.id]
            )
            requiresRestartOnResume = false
        } catch {
            onFailure?(.emptyChapter)
        }
    }

    public func togglePlayback() {
        if state.isPaused {
            if requiresRestartOnResume {
                play()
            } else {
                playbackUseCase.resume()
            }
        } else if state.isPlaying {
            pause()
        } else {
            if state.playbackProgress >= 1, let chapter = activeContext?.chapter {
                updateProgress(chapter: chapter, offset: 0)
            }
            play()
        }
    }

    private func pause() {
        playbackUseCase.pause()
        persistActivePosition(force: true)
    }

    private func stop() {
        persistActivePosition(force: true)
        playbackUseCase.stop()
        requiresRestartOnResume = false
    }

    public func persistPlaybackCheckpoint() {
        persistActivePosition(force: true)
    }

    public func openPosition(bookID: UUID, position: BookReadingPosition) {
        let wasPlaying = state.isPlaying && !state.isPaused
        prepareChapter(bookID: bookID, chapterID: position.chapterID)
        guard let context = activeContext, context.book.id == bookID,
              context.chapter.id == position.chapterID else { return }
        updateProgress(chapter: context.chapter, offset: min(max(position.characterOffset, 0), context.chapter.characterCount))
        persistActivePosition(force: true)
        if wasPlaying { play() }
        else if state.isPaused { requiresRestartOnResume = true }
    }

    public func seek(to fraction: Double) {
        guard let context = activeContext else { return }
        updateProgress(
            chapter: context.chapter,
            offset: playbackUseCase.characterOffset(for: fraction, in: context.chapter)
        )
        persistActivePosition(force: true)
        if state.isPlaying, !state.isPaused {
            play()
        } else if state.isPaused {
            requiresRestartOnResume = true
        }
    }

    public func skip(seconds: TimeInterval) {
        if state.isPlaying {
            playbackUseCase.skip(seconds: seconds)
            return
        }
        guard let chapter = activeContext?.chapter, chapter.characterCount > 0 else { return }
        let target = playbackUseCase.skippedCharacterOffset(
            currentOffset: state.currentCharacterOffset,
            seconds: seconds,
            rate: state.readingRate,
            in: chapter
        )
        seek(to: Double(target) / Double(chapter.characterCount))
    }

    public func setReadingRate(_ rate: Double) {
        state.readingRate = playbackUseCase.normalizedRate(rate)
        if let bookID = state.activeBookID {
            state.savedReadingRates[bookID] = state.readingRate
        }
        applyPlaybackSettingChange()
    }

    public func setSpeechSelection(_ selection: SpeechSelection) {
        guard let book = activeContext?.book,
              let resolved = selection.resolved(for: book.language),
              state.savedSpeechSelections[book.id] != resolved else { return }
        state.savedSpeechSelections[book.id] = resolved
        applyPlaybackSettingChange()
    }

    public func speechSelection(for book: Book) -> SpeechSelection {
        state.savedSpeechSelections[book.id]
            ?? playbackUseCase.defaultSpeechSelection(for: book.language)
    }

    private func applyPlaybackSettingChange() {
        persistActivePosition(force: true)
        if state.isPlaying, !state.isPaused {
            play()
        } else if state.isPaused {
            requiresRestartOnResume = true
        }
    }

    public func setAutomaticallyPlaysNextChapter(_ enabled: Bool) {
        state.automaticallyPlaysNextChapter = enabled
    }

    public var canMoveToPreviousChapter: Bool {
        adjacentChapter(offset: -1) != nil
    }

    public var canMoveToNextChapter: Bool {
        adjacentChapter(offset: 1) != nil
    }

    public func moveToPreviousChapter() {
        moveToAdjacentChapter(offset: -1, startsPlayback: state.isPlaying && !state.isPaused)
    }

    public func moveToNextChapter() {
        moveToAdjacentChapter(offset: 1, startsPlayback: state.isPlaying && !state.isPaused)
    }

    private var activeContext: (book: Book, chapter: BookChapter)? {
        guard let activeBookID = state.activeBookID,
              let activeChapterID = state.activeChapterID,
              let book = book(id: activeBookID),
              let chapter = book.chapters.first(where: { $0.id == activeChapterID }) else {
            return nil
        }
        return (book, chapter)
    }

    private func bindPlaybackEvents() {
        playbackUseCase.onProgress = { [weak self] progress in
            guard let self,
                  self.state.activeChapterID == progress.chapterID,
                  let chapter = self.activeContext?.chapter else { return }
            self.updateProgress(chapter: chapter, offset: progress.characterOffset)
        }
        playbackUseCase.onFinished = { [weak self] in
            guard let self else { return }
            self.persistActivePosition(force: true)
            if self.state.automaticallyPlaysNextChapter {
                self.moveToAdjacentChapter(offset: 1, startsPlayback: true)
            }
        }
        playbackUseCase.onStateChanged = { [weak self] state in
            guard let self else { return }
            switch state {
            case .playing:
                self.state.isPlaying = true
                self.state.isPaused = false
            case .paused:
                self.state.isPlaying = true
                self.state.isPaused = true
                self.persistActivePosition(force: true)
            case .stopped:
                self.state.isPlaying = false
                self.state.isPaused = false
                self.persistActivePosition(force: true)
            }
        }
        playbackUseCase.onPreviousChapterRequested = { [weak self] in
            self?.moveToAdjacentChapter(offset: -1, startsPlayback: true)
        }
        playbackUseCase.onNextChapterRequested = { [weak self] in
            self?.moveToAdjacentChapter(offset: 1, startsPlayback: true)
        }
        playbackUseCase.onFailure = { [weak self] failure in
            self?.onFailure?(.speech(failure))
        }
    }

    private func updateProgress(
        chapter: BookChapter,
        offset: Int,
        recordsCheckpoint: Bool = true
    ) {
        state.currentCharacterOffset = min(max(offset, 0), chapter.characterCount)
        state.playbackProgress = chapter.characterCount == 0
            ? 0
            : Double(state.currentCharacterOffset) / Double(chapter.characterCount)
        guard let activeBookID = state.activeBookID,
              let index = state.books.firstIndex(where: { $0.id == activeBookID }) else { return }
        state.books[index].updatePlaybackPosition(
            chapterID: chapter.id,
            characterOffset: state.currentCharacterOffset
        )
        if recordsCheckpoint { persistActivePosition(force: false) }
    }

    private func persistActivePosition(force: Bool) {
        guard let activeBookID = state.activeBookID,
              let activeChapterID = state.activeChapterID,
              let book = book(id: activeBookID) else { return }
        do {
            let checkpoint = try checkpointUseCase.recordProgress(
                in: book,
                chapterID: activeChapterID,
                characterOffset: state.currentCharacterOffset,
                rateMultiplier: state.readingRate,
                speechSelection: state.savedSpeechSelections[activeBookID],
                force: force
            )
            apply(checkpoint, to: activeBookID)
        } catch {
            onFailure?(.checkpoint)
        }
    }

    private func apply(_ checkpoint: BookPlaybackCheckpoint, to bookID: UUID) {
        guard let index = state.books.firstIndex(where: { $0.id == bookID }) else { return }
        state.books[index].updatePlaybackPosition(
            chapterID: checkpoint.position.chapterID,
            characterOffset: checkpoint.position.characterOffset
        )
        guard let furthest = checkpoint.furthestPosition else { return }
        state.books[index].updateFurthestPosition(
            chapterID: furthest.chapterID,
            characterOffset: furthest.characterOffset
        )
    }

    private func adjacentChapter(offset: Int) -> BookChapter? {
        guard let context = activeContext else { return nil }
        guard let currentIndex = context.book.chapters.firstIndex(where: {
            $0.id == context.chapter.id
        }) else { return nil }
        let targetIndex = currentIndex + offset
        guard context.book.chapters.indices.contains(targetIndex) else { return nil }
        return context.book.chapters[targetIndex]
    }

    private func moveToAdjacentChapter(offset: Int, startsPlayback: Bool) {
        guard let activeBookID = state.activeBookID,
              let chapter = adjacentChapter(offset: offset) else { return }
        prepareChapter(bookID: activeBookID, chapterID: chapter.id)
        if startsPlayback { play() }
    }

    private func updateChapterNavigationAvailability() {
        playbackUseCase.setChapterNavigation(
            previousEnabled: canMoveToPreviousChapter,
            nextEnabled: canMoveToNextChapter
        )
    }

}
