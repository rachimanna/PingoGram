import AVFoundation
import UIKit

/// Choosing a voice for the microphone. A tap both chooses it and plays how it sounds.
public final class PingoVoicePage: PingoPage {
    private let core: PingoCore
    private let pet = PingoChatPet(isAlwaysThere: true)
    private let bubble = PingoBubbleView(title: "Это смена голоса", text: "Нажми, чтобы попробовать")
    private let headings = PingoVoice.groups.map { PingoPlateLabel(heading: true, $0.title) }
    private let cards: [PingoVoiceCard]
    private let pitchHeading = PingoPlateLabel(heading: true, "Высота голоса")
    private let pitchCard = PingoPitchCard()
    private let note = PingoPlateLabel(heading: false, "Голос меняется в звонках, голосовых чатах, голосовых сообщениях и кружках.")
    private let player = PingoVoicePlayer()
    private var isPlaying = false
    /// The hint goes away after the first tap, and Pingo gets the whole card.
    private var isHintShown = true

    public init(core: PingoCore, isDark: Bool) {
        self.core = core
        self.cards = [PingoVoiceCard(voices: [nil])] + PingoVoice.groups.map { PingoVoiceCard(voices: $0.voices) }
        super.init(title: "Голос", isDark: isDark)
        for card in self.cards {
            self.addPanel(card)
            for row in card.rows {
                row.addTarget(self, action: #selector(self.rowPressed(_:)), for: .touchUpInside)
            }
        }
        self.addPanel(self.pitchCard)
        for label in self.headings + [self.pitchHeading, self.note] {
            self.scroll.addSubview(label)
        }
        self.scroll.addSubview(self.pet)
        self.scroll.addSubview(self.bubble)
        self.pitchCard.slider.addTarget(self, action: #selector(self.pitchChosen), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        self.pitchCard.slider.value = Float(core.voicePitch)
        self.player.ended = { [weak self] in
            self?.isPlaying = false
            self?.reload(animated: false)
        }
        self.reload(animated: false)
    }

    required init?(coder: NSCoder) { return nil }

    override public func setVisible(_ visible: Bool) {
        super.setVisible(visible)
        if visible {
            self.reload(animated: false)
        } else {
            self.isPlaying = false
            self.player.stop()
        }
    }

    override func reload(animated: Bool) {
        let style = self.style, current = PingoVoice.current
        for card in self.cards {
            for row in card.rows {
                row.update(isCurrent: row.voice == current, isPlaying: self.isPlaying, style: style)
            }
        }
        for label in self.headings + [self.pitchHeading, self.note] {
            label.apply(style: style)
        }
        self.bubble.apply(style: style)
        self.pitchCard.update(isEnabled: current != nil, style: style)
        self.relayout()
    }

    @objc private func rowPressed(_ row: PingoVoiceRow) {
        let isSame = row.voice == PingoVoice.current
        if isSame && self.isPlaying {
            self.isPlaying = false
            self.player.stop()
        } else {
            if !isSame {
                UISelectionFeedbackGenerator().selectionChanged()
                PingoVoice.choose(row.voice)
            }
            self.isPlaying = true
            self.player.play(row.voice?.sample ?? "pingo-voice-me")
        }
        if self.isHintShown {
            self.isHintShown = false
            UIView.animate(withDuration: 0.18, animations: { self.bubble.alpha = 0 }, completion: { _ in self.relayout() })
        }
        self.reload(animated: true)
    }

    @objc private func pitchChosen() {
        let slider = self.pitchCard.slider, pitch = Int(slider.value.rounded())
        slider.setValue(Float(pitch), animated: true)
        if pitch != self.core.voicePitch {
            self.core.voicePitch = pitch
            PingoVoiceCall.refresh()
        }
    }

    override func layoutContent(x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        let bubble = self.bubble.fit(width: width - 130)
        // While the hint is there it is taller than Pingo.
        var y = y + 10 + (self.bubble.alpha == 0 ? PingoChatPet.height : max(PingoChatPet.height, bubble.height + 8))
        let left = self.bubble.alpha == 0 ? 20 : bubble.width + 16
        self.bubble.frame = CGRect(x: x, y: y - 8 - bubble.height, width: bubble.width, height: bubble.height)
        self.pet.frame = CGRect(x: x + left, y: y - PingoChatPet.height, width: width - left - 20, height: PingoChatPet.height)
        self.pet.update(width: self.pet.bounds.width, isBusy: false)
        for (i, card) in self.cards.enumerated() {
            if i > 0 {
                y = self.headings[i - 1].place(x: x, y: y + 20, width: width) + 6
            }
            let height = card.layout(width: width)
            card.frame = CGRect(x: x, y: y, width: width, height: height)
            y += height
        }
        y = self.pitchHeading.place(x: x, y: y + 20, width: width) + 6
        self.pitchCard.frame = CGRect(x: x, y: y, width: width, height: 52)
        self.pitchCard.layout()
        return self.note.place(x: x, y: y + 52 + 10, width: width)
    }
}

private final class PingoVoiceCard: PingoPanelView {
    let rows: [PingoVoiceRow]

    init(voices: [PingoVoice?]) {
        self.rows = voices.enumerated().map { PingoVoiceRow(voice: $1, isFirst: $0 == 0) }
        super.init()
        for row in self.rows {
            self.addSubview(row)
        }
    }

    required init?(coder: NSCoder) { return nil }

    func layout(width: CGFloat) -> CGFloat {
        for (i, row) in self.rows.enumerated() {
            row.frame = CGRect(x: 0, y: CGFloat(i) * 52, width: width, height: 52)
        }
        return CGFloat(self.rows.count) * 52
    }
}

/// A check mark, the name, what the voice is like and, on the chosen one, play or stop.
private final class PingoVoiceRow: UIControl {
    let voice: PingoVoice?
    private let check = UIImageView(image: PingoVoiceRow.icon("checkmark", 17))
    private let title = UILabel()
    private let hint = UILabel()
    private let sound = UIImageView()
    private let line = UIView()
    private var pressed: UIColor?
    private var isCurrent = false

    private static func icon(_ name: String, _ size: CGFloat) -> UIImage? {
        return UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .semibold))
    }

    init(voice: PingoVoice?, isFirst: Bool) {
        self.voice = voice
        super.init(frame: .zero)
        self.title.text = voice?.title ?? "Мой голос"
        self.title.font = .systemFont(ofSize: 17)
        self.hint.text = voice?.hint ?? "без изменений"
        self.hint.font = .systemFont(ofSize: 16)
        self.hint.textAlignment = .right
        self.hint.adjustsFontSizeToFitWidth = true
        self.check.contentMode = .center
        self.sound.contentMode = .center
        self.line.isHidden = isFirst
        for view in [self.line, self.check, self.title, self.hint, self.sound] {
            self.addSubview(view)
        }
        self.isAccessibilityElement = true
        self.accessibilityLabel = [self.title.text, self.hint.text].compactMap { $0 }.joined(separator: ", ")
        self.accessibilityHint = "Выбирает и проигрывает пример"
    }

    required init?(coder: NSCoder) { return nil }

    override var isHighlighted: Bool {
        didSet {
            self.backgroundColor = self.isHighlighted ? self.pressed : nil
            self.superview?.layer.masksToBounds = self.isHighlighted
        }
    }

    func update(isCurrent: Bool, isPlaying: Bool, style: PingoStyle) {
        self.isCurrent = isCurrent
        self.pressed = style.pressed
        self.title.textColor = style.text
        self.hint.textColor = style.secondary
        self.line.backgroundColor = style.line
        self.check.tintColor = style.accent
        self.sound.tintColor = style.accent
        self.check.isHidden = !isCurrent
        self.sound.isHidden = !isCurrent
        if isCurrent {
            self.sound.image = PingoVoiceRow.icon(isPlaying ? "stop.fill" : "play.fill", 16)
        }
        self.accessibilityTraits = isCurrent ? [.button, .selected] : .button
        self.setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = self.bounds.width, height = self.bounds.height
        self.check.frame = CGRect(x: 14, y: 0, width: 24, height: height)
        let name = min(ceil(self.title.intrinsicContentSize.width), width - 150)
        self.title.frame = CGRect(x: 50, y: 0, width: name, height: height)
        self.sound.frame = CGRect(x: width - 40, y: 0, width: 24, height: height)
        let right = width - 16 - (self.isCurrent ? 36 : 0)
        self.hint.frame = CGRect(x: 50 + name + 12, y: 0, width: right - 62 - name, height: height)
        self.line.frame = CGRect(x: 50, y: 0, width: width - 66, height: 1 / UIScreen.main.scale)
    }
}

private final class PingoPitchCard: PingoPanelView {
    let slider = UISlider()
    private let lower = UILabel()
    private let higher = UILabel()

    override init() {
        super.init()
        self.slider.minimumValue = -12
        self.slider.maximumValue = 12
        self.slider.accessibilityLabel = "Высота голоса"
        for (label, text) in [(self.lower, "Ниже"), (self.higher, "Выше")] {
            label.text = text
            label.font = .systemFont(ofSize: 15)
            label.isAccessibilityElement = false
            self.addSubview(label)
        }
        self.addSubview(self.slider)
    }

    required init?(coder: NSCoder) { return nil }

    func update(isEnabled: Bool, style: PingoStyle) {
        self.slider.isEnabled = isEnabled
        self.slider.minimumTrackTintColor = style.accent
        self.slider.maximumTrackTintColor = style.line
        self.lower.textColor = style.secondary
        self.higher.textColor = style.secondary
    }

    func layout() {
        let left = ceil(self.lower.intrinsicContentSize.width), right = ceil(self.higher.intrinsicContentSize.width)
        self.lower.frame = CGRect(x: 18, y: 0, width: left, height: self.bounds.height)
        self.higher.frame = CGRect(x: self.bounds.width - 18 - right, y: 0, width: right, height: self.bounds.height)
        self.slider.frame = CGRect(x: 18 + left + 14, y: 4, width: self.bounds.width - 36 - left - right - 28, height: 44)
    }
}

/// What Pingo says.
private final class PingoBubbleView: UIView {
    private let label = UILabel()

    init(title: String, text: String) {
        super.init(frame: .zero)
        self.isUserInteractionEnabled = false
        self.layer.cornerRadius = 18
        self.layer.cornerCurve = .continuous
        let words = NSMutableAttributedString(string: title + "\n", attributes: [.font: UIFont.systemFont(ofSize: 13, weight: .semibold)])
        words.append(NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 13)]))
        self.label.attributedText = words
        self.label.numberOfLines = 0
        self.addSubview(self.label)
    }

    required init?(coder: NSCoder) { return nil }

    func apply(style: PingoStyle) {
        self.backgroundColor = style.plate
        self.label.textColor = style.text
    }

    func fit(width: CGFloat) -> CGSize {
        let size = self.label.sizeThatFits(CGSize(width: width - 26, height: .greatestFiniteMagnitude))
        self.label.frame = CGRect(x: 13, y: 7, width: ceil(size.width), height: ceil(size.height))
        return CGSize(width: ceil(size.width) + 26, height: ceil(size.height) + 14)
    }
}

/// Plays the short recordings away from the main thread: waking the sound up takes a moment.
private final class PingoVoicePlayer: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
    /// Called on the main thread when a recording played to its end.
    var ended: (() -> Void)?

    private let queue = DispatchQueue(label: "app.pingogram.voice.sample", qos: .userInitiated)
    private var player: AVAudioPlayer?
    private var tookSession = false

    func play(_ name: String) {
        self.queue.async {
            self.player?.stop()
            self.player = nil
            let session = AVAudioSession.sharedInstance()
            // A call keeps the sound as it is.
            if session.category != .playAndRecord && !self.tookSession {
                self.tookSession = true
                try? session.setCategory(.playback)
            }
            guard let file = PingoAssets.url(name, "mp3"), let player = try? AVAudioPlayer(contentsOf: file) else {
                self.finished()
                return
            }
            player.delegate = self
            self.player = player
            if !player.play() {
                self.finished()
            }
        }
    }

    func stop() {
        self.queue.async {
            self.player?.stop()
            self.release()
        }
    }

    private func release() {
        self.player = nil
        if self.tookSession {
            self.tookSession = false
            let session = AVAudioSession.sharedInstance()
            if session.category == .playback {
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                try? session.setCategory(.ambient)
            }
        }
    }

    private func finished() {
        self.release()
        DispatchQueue.main.async { self.ended?() }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        self.queue.async {
            // Another one may have begun meanwhile.
            if self.player === player {
                self.finished()
            }
        }
    }
}
