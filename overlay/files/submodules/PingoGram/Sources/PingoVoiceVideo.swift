import AVFoundation
import Foundation

/// Changes the voice in a finished round video. The picture is copied as it is.
public enum PingoVoiceVideo {
    /// Calls back on the main thread with the file to use. Nil when the voice could not be changed: the user must
    /// not send their own voice while believing it is another.
    public static func change(path: String, _ done: @escaping (String?) -> Void) {
        guard PingoVoice.current != nil else {
            return done(path)
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let source = URL(fileURLWithPath: path)
            let result = source.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".voice.mp4")
            var isDone = self.convert(source, to: result)
            if isDone {
                do {
                    _ = try FileManager.default.replaceItemAt(source, withItemAt: result)
                } catch {
                    NSLog("PingoGram: the video with another voice was not kept, \(error)")
                    isDone = false
                }
            }
            if !isDone {
                try? FileManager.default.removeItem(at: result)
            }
            DispatchQueue.main.async { done(isDone ? path : nil) }
        }
    }

    static func convert(_ source: URL, to result: URL) -> Bool {
        let asset = AVURLAsset(url: source)
        guard let picture = asset.tracks(withMediaType: .video).first else {
            return false
        }
        guard let sound = asset.tracks(withMediaType: .audio).first else {
            return (try? FileManager.default.copyItem(at: source, to: result)) != nil
        }
        let rate = 48000.0
        guard let samples = self.voice(of: sound, in: asset, rate: rate), !samples.isEmpty else {
            return false
        }
        try? FileManager.default.removeItem(at: result)
        guard let reader = try? AVAssetReader(asset: asset), let writer = try? AVAssetWriter(outputURL: result, fileType: .mp4) else {
            return false
        }
        let frames = AVAssetReaderTrackOutput(track: picture, outputSettings: nil)
        frames.alwaysCopiesSampleData = false
        let format = picture.formatDescriptions.first.map { $0 as! CMFormatDescription }
        let pictureInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
        pictureInput.transform = picture.preferredTransform
        let soundInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000,
        ])
        guard reader.canAdd(frames), writer.canAdd(pictureInput), writer.canAdd(soundInput) else {
            return false
        }
        reader.add(frames)
        writer.add(pictureInput)
        writer.add(soundInput)
        guard reader.startReading(), writer.startWriting() else {
            return false
        }
        writer.startSession(atSourceTime: .zero)

        let copy = PingoVoiceCopy(frames: frames, samples: samples, rate: rate, start: sound.timeRange.start)
        let both = DispatchGroup()
        both.enter()
        copy.write(to: pictureInput, on: DispatchQueue(label: "app.pingogram.voice.picture"), next: { copy.nextFrame() }, end: { both.leave() })
        both.enter()
        copy.write(to: soundInput, on: DispatchQueue(label: "app.pingogram.voice.sound"), next: { copy.nextSound() }, end: { both.leave() })
        // A failed writer may never make the other input ready again.
        guard both.wait(timeout: .now() + 90) == .success,
              reader.status == .completed, writer.status == .writing, copy.complete else {
            reader.cancelReading()
            writer.cancelWriting()
            return false
        }
        let written = DispatchSemaphore(value: 0)
        writer.finishWriting { written.signal() }
        guard written.wait(timeout: .now() + 30) == .success else {
            writer.cancelWriting()
            return false
        }
        guard writer.status == .completed,
              let audio = AVURLAsset(url: result).tracks(withMediaType: .audio).first else {
            return false
        }
        // Allow for AAC packet padding and encoder delay.
        return abs(audio.timeRange.duration.seconds - Double(samples.count) / rate) < 0.15
    }

    private static func voice(of track: AVAssetTrack, in asset: AVAsset, rate: Double) -> [Int16]? {
        guard let reader = try? AVAssetReader(asset: asset), let recorder = PingoVoiceRecorder(rate: rate) else {
            return nil
        }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        guard reader.canAdd(output) else {
            return nil
        }
        reader.add(output)
        guard reader.startReading() else {
            return nil
        }
        var result: [Int16] = [], piece: [Int16] = []
        while let buffer = output.copyNextSampleBuffer() {
            // Between the pieces there can be marks without any sound.
            guard CMSampleBufferGetNumSamples(buffer) > 0 else {
                continue
            }
            guard let block = CMSampleBufferGetDataBuffer(buffer) else {
                return nil
            }
            let size = CMBlockBufferGetDataLength(block)
            guard size > 0, size % 2 == 0 else { return nil }
            piece = [Int16](repeating: 0, count: size / 2)
            let status = piece.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: size / 2 * 2, destination: $0.baseAddress!) }
            guard status == noErr else { return nil }
            result.append(contentsOf: piece.withUnsafeBufferPointer { recorder.feed($0) })
        }
        result.append(contentsOf: recorder.finish())
        return reader.status == .completed ? result : nil
    }
}

/// Hands out what the new file is made of. Each half is used on its own queue.
final class PingoVoiceCopy: @unchecked Sendable {
    private let frames: AVAssetReaderTrackOutput?
    private let samples: [Int16]
    private let rate: Double
    private let start: CMTime
    private var place = 0
    private let format: CMAudioFormatDescription?

    init(frames: AVAssetReaderTrackOutput?, samples: [Int16], rate: Double, start: CMTime) {
        self.frames = frames
        self.samples = samples
        self.rate = rate
        self.start = start
        var sound = AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
        )
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &sound, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        self.format = format
    }

    // Each queue owns one flag. The caller reads both only after both queues leave the group.
    private var videoOK = false
    private var audioOK = false
    var complete: Bool { videoOK && audioOK && place == samples.count }

    func write(to input: AVAssetWriterInput, on queue: DispatchQueue, next: @escaping @Sendable () -> CMSampleBuffer?, end: @escaping @Sendable () -> Void) {
        nonisolated(unsafe) let input = input
        nonisolated(unsafe) var isOver = false
        input.requestMediaDataWhenReady(on: queue) {
            while !isOver && input.isReadyForMoreMediaData {
                let buffer = next()
                guard let buffer, input.append(buffer) else {
                    isOver = true
                    if buffer == nil {
                        if input.mediaType == .audio {
                            self.audioOK = self.place == self.samples.count
                        } else {
                            self.videoOK = true
                        }
                    }
                    input.markAsFinished()
                    end()
                    return
                }
            }
        }
    }

    func nextFrame() -> CMSampleBuffer? {
        return self.frames?.copyNextSampleBuffer()
    }

    func nextSound() -> CMSampleBuffer? {
        let count = min(4800, self.samples.count - self.place)
        guard count > 0, let format = self.format else {
            return nil
        }
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: count * 2, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: count * 2, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr, let block else {
            return nil
        }
        let status = self.samples.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!.advanced(by: self.place * 2), blockBuffer: block, offsetIntoDestination: 0, dataLength: count * 2) }
        guard status == noErr else {
            return nil
        }
        var buffer: CMSampleBuffer?
        let time = CMTimeAdd(self.start, CMTime(value: CMTimeValue(self.place), timescale: CMTimeScale(self.rate)))
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: count, presentationTimeStamp: time, packetDescriptions: nil, sampleBufferOut: &buffer) == noErr, let buffer else { return nil }
        self.place += count
        return buffer
    }
}
