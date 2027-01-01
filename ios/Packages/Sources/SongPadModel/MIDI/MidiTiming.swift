import Foundation

/// 48 kHz · 480 PPQ · 120 BPM => 24,000 frames/quarter and 1 tick = exactly 50 frames.
public enum MidiTiming: Sendable {
    public static let ppq: Int = 480
    public static let bpm: Int = 120
    public static let microsPerQuarter: Int = 60_000_000 / bpm // 500,000
    public static let framesPerQuarter: Int = AudioFormat.sampleRate * 60 / bpm // 24,000
    public static let framesPerTick: Int = framesPerQuarter / ppq // 50

    public static func frameToTick(_ frameIndex: Int64) -> Int64 {
        frameIndex / Int64(framesPerTick)
    }

    public static func tickToFrame(_ tick: Int64) -> Int64 {
        tick * Int64(framesPerTick)
    }
}
