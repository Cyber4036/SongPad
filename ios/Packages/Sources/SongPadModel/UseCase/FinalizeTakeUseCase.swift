import Foundation

public protocol TranscodeScheduler: Sendable {
    func enqueue(takeId: String)
}

public final class FinalizeTakeUseCase: Sendable {
    private let engine: any AudioRecorderEngine
    private let midi: any MidiCaptureEngine
    private let takes: any TakeRepository
    private let settings: any SettingsRepository
    private let transcodes: any TranscodeScheduler

    public init(
        engine: any AudioRecorderEngine,
        midi: any MidiCaptureEngine,
        takes: any TakeRepository,
        settings: any SettingsRepository,
        transcodes: any TranscodeScheduler
    ) {
        self.engine = engine
        self.midi = midi
        self.takes = takes
        self.settings = settings
        self.transcodes = transcodes
    }

    public func invoke(
        session: CaptureSession,
        takeName: String,
        newSongName: String?
    ) async -> Result<Take, DomainException> {
        let audioResult = await engine.stopAndCommit(takeId: session.takeId)
        let audio: CapturedAudio
        switch audioResult {
        case .success(let captured):
            audio = captured
        case .failure(let error):
            return .failure(error)
        }

        if audio.frames <= 0 {
            return domainFailure(CaptureError.nothingCaptured)
        }

        let midiAsset: MidiAsset?
        if session.type == .voice {
            midi.reset()
            midiAsset = nil
        } else {
            switch await midi.commit(takeId: session.takeId) {
            case .success(let asset):
                midiAsset = asset
            case .failure(let error):
                return .failure(error)
            }
        }

        let trimmedName = takeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName: String
        if trimmedName.isEmpty {
            resolvedName = await takes.nextDefaultName(type: session.type)
        } else {
            resolvedName = trimmedName
        }

        let trimmedSongName = newSongName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedNewSongName: String?
        if session.songId == nil, let trimmedSongName, !trimmedSongName.isEmpty {
            resolvedNewSongName = trimmedSongName
        } else {
            resolvedNewSongName = nil
        }

        let draft = TakeDraft(
            takeId: session.takeId,
            name: resolvedName,
            type: session.type,
            songId: session.songId,
            newSongName: resolvedNewSongName,
            audio: audio,
            midi: midiAsset,
            qualityMode: session.qualityMode
        )

        let commitResult = await takes.commit(draft: draft)
        if case .success(let committedTake) = commitResult {
            await settings.markFirstTakeSaved()
            transcodes.enqueue(takeId: committedTake.id)
        }
        return commitResult
    }
}
