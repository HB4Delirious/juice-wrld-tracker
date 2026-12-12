import AVFoundation
import MediaToolbox

/// How loud the music is right now, and how much bass, read from the audio as it plays (an audio tap on the song).
/// The player's visuals all read this one meter once a frame, so they move together.
final class LevelMeter: @unchecked Sendable {
    static let shared = LevelMeter()

    struct Reading {
        var level: Float      // 0…1, loudness against the song's own recent peak
        var bass: Float       // 0…1, the low end (kicks, 808s)
        var spin: Double      // degrees the disc has turned (faster when it's loud)
        var history: [Float]  // the last readings, newest last: the ring of bars around the hole
        var beats: [Beat]     // the recent beats, newest last: the rings and sparks sent out from the hole
    }

    struct Beat { var age: Double; var seed: UInt64 } // seconds since it hit; a number fixed for that beat (where its sparks fly)

    private let lock = NSLock()
    // written by the audio thread
    private var rawLevel: Float = 0, rawBass: Float = 0, peak: Float = 0.05, bassPeak: Float = 0.05, low: Float = 0, heard = Date.distantPast
    // the smoothed values the screen sees
    private var level: Float = 0, bass: Float = 0, bassAverage: Float = 0, spin: Double = 0, last = Date()
    private var history = [Float](repeating: 0, count: 72), beatTimes: [Date] = [], lastBeat = Date.distantPast

    /// The audio mix that taps `asset`'s sound for the meter (nil when it has no audio track yet).
    func mix(for asset: AVAsset) async -> AVAudioMix? {
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque()),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: nil, prepare: nil, unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
                Unmanaged<LevelMeter>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                    .measure(UnsafeMutableAudioBufferListPointer(buffers), frames: Int(framesOut.pointee))
            })
        // Newer SDKs hand the tap back managed; Xcode 16's (CI) still hands back an Unmanaged one we own.
        #if compiler(>=6.2)
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr, let tap else { return nil }
        #else
        var made: Unmanaged<MTAudioProcessingTap>?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &made) == noErr,
              let tap = made?.takeRetainedValue() else { return nil }
        #endif
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return mix
    }

    /// On the audio thread: the buffer's loudness, and its bass through a simple low-pass (about 150 Hz).
    private func measure(_ list: UnsafeMutableAudioBufferListPointer, frames: Int) {
        var sum: Float = 0, bassSum: Float = 0, n = 0
        var y = low
        for buffer in list {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            for k in 0..<count {
                let x = data[k]
                sum += x * x
                y += 0.021 * (x - y)
                bassSum += y * y
            }
            n += count
        }
        guard n > 0 else { return }
        let rms = (sum / Float(n)).squareRoot(), bassRms = (bassSum / Float(n)).squareRoot()
        lock.lock()
        low = y
        // against the song's own recent peak, so quiet and loud masters both fill the range
        peak = max(rms, peak * 0.9985, 0.02); bassPeak = max(bassRms, bassPeak * 0.9985, 0.01)
        rawLevel = min(1, rms / peak); rawBass = min(1, bassRms / bassPeak)
        heard = Date()
        lock.unlock()
    }

    /// The loudness right now, without advancing the meter (for small indicators off the Player tab; its visuals call read).
    var peek: Float { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(heard) < 0.25 ? rawLevel : 0 }

    /// The smoothed reading for this frame: quick to rise, slower to fall, and zero soon after the music stops.
    func read(at now: Date) -> Reading {
        lock.lock(); defer { lock.unlock() }
        let dt = min(0.1, max(0, now.timeIntervalSince(last))); last = now
        let live = now.timeIntervalSince(heard) < 0.25
        let targetLevel = live ? rawLevel : 0, targetBass = live ? rawBass : 0
        let frames = Float(dt * 60)
        func follow(_ v: Float, _ t: Float) -> Float { v + (t - v) * min(1, (t > v ? 0.55 : 0.12) * frames) }
        level = follow(level, targetLevel); bass = follow(bass, pow(targetBass, 1.6))
        bassAverage += (bass - bassAverage) * min(1, 0.03 * frames)
        // a beat: the bass jumps well above its running average, at most about 4 a second
        if bass > 0.55, bass > bassAverage * 1.35, now.timeIntervalSince(lastBeat) > 0.24 { lastBeat = now; beatTimes.append(now) }
        beatTimes.removeAll { now.timeIntervalSince($0) > 1.6 }
        spin += dt * (4 + Double(level) * 26) // degrees a second: a slow drift, faster with the music
        history.removeFirst(); history.append(max(level * 0.6, bass))
        return Reading(level: level, bass: bass, spin: spin, history: history, beats: beatTimes.map { Beat(age: now.timeIntervalSince($0), seed: UInt64(bitPattern: Int64($0.timeIntervalSinceReferenceDate * 1000))) })
    }
}
