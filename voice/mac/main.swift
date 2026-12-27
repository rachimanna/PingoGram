// Runs the app's own code on a Mac: a recording and a call go through every kind of voice, and so does a video.
import AVFoundation
import Foundation
import PingoCoreC

setvbuf(stdout, nil, _IOLBF, 0)
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
PingoVoiceNet.shared.folder = folder
let home = NSTemporaryDirectory() + "pingo-\(getpid())"
try? FileManager.default.createDirectory(atPath: NSHomeDirectory() + "/Library/Application Support/PingoGram-settings", withIntermediateDirectories: true)
guard let core = PingoCore.start(directory: home) else { fatalError("no core") }

func check(_ isRight: Bool, _ words: String) {
    print(isRight ? "::notice::\(words)" : "::error::\(words)")
    if !isRight { exit(1) }
}
let list = #"{"apps":[{"versions":[{"version":"13.5","buildVersion":"77","downloadURL":"https://github.com/pingogram/pingogram.github.io/releases/download/build-77/PingoGram.ipa","size":1,"pingoNews":{"added":[{"icon":"mic","title":"a","text":"b"}],"fixed":[{"about":"c","what":["d"]}]}}]}]}"#
check(PingoUpdate.newest(Data(list.utf8))?.news?.fixed.count == 1 && PingoUpdate.newest(Data(list.replacingOccurrences(of: "github.com", with: "example.com").utf8)) == nil && PingoUpdate.newest(Data()) == nil, "update list")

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

// The networks against what the original ones gave for the same numbers.
do {
    let known = try! Data(contentsOf: folder.appendingPathComponent("check.bin")).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    var place = 0
    func take(_ count: Int) -> ArraySlice<Float> { defer { place += count }; return known[place ..< place + count] }
    func fill(_ to: UnsafeMutablePointer<Float>, _ count: Int) { for (i, v) in take(count).enumerated() { to[i] = v } }
    func alike(_ a: UnsafePointer<Float>, _ b: ArraySlice<Float>) -> Float {
        var ab: Float = 0, aa: Float = 0, bb: Float = 0
        for (i, v) in b.enumerated() { ab += a[i] * v; aa += a[i] * a[i]; bb += v * v }
        return ab / sqrt(aa * bb)
    }
    let begun = Date()
    guard let networks = PingoVoiceNetworks(folder: folder) else { print("::error::the networks did not load"); exit(1) }
    print("::notice::loading \(Date().timeIntervalSince(begun)) s, one job \(networks.time() * 1000) ms")
    fill(networks.spectrum, 513 * 48); fill(networks.noise, 192 * 48); fill(networks.mine, 256); fill(networks.wants, 256)
    let wave = take(6144)
    fill(networks.heard, 513 * 172)
    let who = take(256)
    networks.draw { made in let a = made.map { alike($0, wave) } ?? 0; check(a > 0.9, "voice network is alike \(a)") }
    networks.listen { made in let a = made.map { alike($0, who) } ?? 0; check(a > 0.95, "listening network is alike \(a)") }
}

let begun = Date()
let hasNetwork = PingoVoiceNet.shared.load()
print("::notice::networks: \(hasNetwork), \(Date().timeIntervalSince(begun)) s")
for voice in [PingoVoice.alina, .anime, .malysh, .dedushka, .monstr, .racia] {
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
var pattern = "", silent = 0, pauses = 0, piece = [Int16](repeating: 0, count: 480)
let clock = Date()
for i in 0 ..< 700 {
    let at = (i * 480) % (sound.count - 480)
    for k in 0 ..< 480 { piece[k] = sound[at + k] }
    if i > 200 && piece.allSatisfy({ $0 == 0 }) { pauses += 1 }
    PingoVoiceCall.filter(&piece, 480, 48000)
    if i > 200 && piece.allSatisfy({ $0 == 0 }) { silent += 1 }
    pattern += piece.allSatisfy({ abs($0) < 30 }) ? "_" : "#"
    Thread.sleep(until: clock.addingTimeInterval(Double(i + 1) / 100))
}
print(pattern)
// The sound has pauses of its own; the changed voice may add only a few.
check(silent < pauses + 15 && silent < 450, "call: \(silent) silent pieces of 500, \(pauses) of them pauses, networks \(PingoVoiceNet.shared.state)")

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
    check(group.wait(timeout: .now() + 30) == .success, "test writer stalled")
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    check(done.wait(timeout: .now() + 30) == .success, "test writer did not finish")
    check(writer.status == .completed, "test video: \(String(describing: writer.error))")
}
let from = URL(fileURLWithPath: home + "/a.mp4"), to = URL(fileURLWithPath: home + "/b.mp4")
video(from)
let started = Date()
let isDone = PingoVoiceVideo.convert(from, to: to)
let spent = Date().timeIntervalSince(started)
let result = AVURLAsset(url: to)
check(isDone && result.tracks.count == 2 && abs(CMTimeGetSeconds(result.duration) - 8) < 0.2, "round video: \(CMTimeGetSeconds(result.duration)) s, \(spent) s of work")

let audioDuration = result.tracks(withMediaType: .audio).first?.timeRange.duration.seconds ?? 0
check(abs(audioDuration - 8) < 0.2, "round video audio: \(audioDuration) s")

/// The Keychain has no place in a test.
enum PingoVault {
    static func settings() -> Data? { return nil }
    static func save(settings: Data) -> Bool { return true }
}
