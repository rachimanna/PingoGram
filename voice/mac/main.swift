// Runs the app's own code on a Mac: a recording and a call go through every kind of voice, and so does a video.
import AVFoundation
import Foundation
import PingoCoreC

setvbuf(stdout, nil, _IOLBF, 0)
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
PingoVoiceNet.shared.folder = folder
let home = NSTemporaryDirectory() + "pingo-\(getpid())"
guard let core = PingoCore.start(directory: home) else { fatalError("no core") }

func check(_ isRight: Bool, _ words: String) {
    print(isRight ? "::notice::\(words)" : "::error::\(words)")
    if !isRight { exit(1) }
}
/// A buzz that rises and falls, close enough to a voice.
let rate = 48000.0
var phase = 0.0, low = 0.0
let sound: [Int16] = (0 ..< Int(rate * 8)).map { i in
    let t = Double(i) / rate
    phase += (120 + 25 * sin(t * 3)) / rate
    phase -= floor(phase)
    low += ((phase < 0.1 ? 1.0 : 0.0) - 0.1 - low) * 0.15
    return Int16(low * 14000 * (sin(t * 5) > -0.6 ? 1 : 0))
}
func loudness(_ x: ArraySlice<Int16>) -> Double { return sqrt(x.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(max(1, x.count))) }

let begun = Date()
let hasNetwork = PingoVoiceNet.shared.load()
print("::notice::networks: \(hasNetwork), \(Date().timeIntervalSince(begun)) s")
for voice in [PingoVoice.alina, .malysh, .dedushka, .monstr, .racia] {
    PingoVoice.choose(voice)
    let started = Date()
    guard let recorder = PingoVoiceRecorder(rate: rate) else { fatalError("no recorder") }
    var result: [Int16] = []
    for at in stride(from: 0, to: sound.count, by: 512) {
        result += Array(sound[at ..< min(at + 512, sound.count)]).withUnsafeBufferPointer { recorder.feed($0) }
    }
    result += recorder.finish()
    check(abs(result.count - sound.count) < 1200 && loudness(result[...]) > 300, "\(voice.title): \(result.count) of \(sound.count), loudness \(Int(loudness(result[...]))) of \(Int(loudness(sound[...]))), \(Date().timeIntervalSince(started)) s for 8 s")
}

PingoVoice.choose(.alina)
var silent = 0, piece = [Int16](repeating: 0, count: 480)
let clock = Date()
for i in 0 ..< 700 {
    let at = (i * 480) % (sound.count - 480)
    for k in 0 ..< 480 { piece[k] = sound[at + k] }
    PingoVoiceCall.filter(&piece, 480, 48000)
    if i > 200 && piece.allSatisfy({ $0 == 0 }) { silent += 1 }
    Thread.sleep(until: clock.addingTimeInterval(Double(i + 1) / 100))
}
check(silent < 60, "call: \(silent) silent pieces of 500, networks \(PingoVoiceNet.shared.state)")

// A video with a picture and this sound.
func video(_ url: URL) {
    try? FileManager.default.removeItem(at: url)
    let writer = try! AVAssetWriter(outputURL: url, fileType: .mp4)
    let picture = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 400, AVVideoHeightKey: 400])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: picture, sourcePixelBufferAttributes: nil)
    let voice = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000])
    writer.add(picture); writer.add(voice)
    writer.startWriting(); writer.startSession(atSourceTime: .zero)
    let group = DispatchGroup()
    group.enter()
    nonisolated(unsafe) var frame = 0
    picture.requestMediaDataWhenReady(on: DispatchQueue(label: "p")) {
        while picture.isReadyForMoreMediaData {
            if frame == 240 { picture.markAsFinished(); group.leave(); return }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 400, 400, kCVPixelFormatType_32BGRA, nil, &buffer)
            adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30)); frame += 1
        }
    }
    group.enter()
    let source = PingoVoiceCopy(frames: nil, samples: sound, rate: rate, start: .zero)
    source.write(to: voice, on: DispatchQueue(label: "s"), next: { source.nextSound() }, end: { group.leave() })
    group.wait()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    check(writer.status == .completed, "test video: \(String(describing: writer.error))")
}
let from = URL(fileURLWithPath: home + "/a.mp4"), to = URL(fileURLWithPath: home + "/b.mp4")
video(from)
let started = Date()
let isDone = PingoVoiceVideo.convert(from, to: to)
let spent = Date().timeIntervalSince(started)
let result = AVURLAsset(url: to)
check(isDone && result.tracks.count == 2 && abs(CMTimeGetSeconds(result.duration) - 8) < 0.2, "round video: \(CMTimeGetSeconds(result.duration)) s, \(spent) s of work")
