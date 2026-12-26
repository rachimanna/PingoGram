import UIKit

/// The whole screen when a newer PingoGram is out: Pingo stands on the snow and says so in a message of his own.
public final class PingoUpdateScreen: UIViewController {
    /// Comes after the screen is gone.
    public var update: (() -> Void)?
    public var later: (() -> Void)?

    private let build: Int
    private let photo = UIImageView(), snow = PingoSnowView(.page), scroll = UIScrollView()
    private let card = PingoPanelView(), pet = UIImageView()
    private let bubble = UIView(), tail = CAShapeLayer(), words = UILabel()
    private let heading = UILabel(), text = UILabel()
    private let updateButton = UIButton(type: .custom), laterButton = UIButton(type: .system)
    private var hasEntered = false

    /// One of his pixels here, in points.
    private static let dot: CGFloat = 4
    /// Where he stands facing us in the picture of his poses, and how big one pose is.
    private static let pose = CGRect(x: 16 * 42, y: 0, width: 42, height: 36)

    public init(build: Int) {
        self.build = build
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .fullScreen
        self.modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { return nil }

    override public var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        return self.traitCollection.userInterfaceIdiom == .pad ? .all : .portrait
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        self.photo.contentMode = .scaleAspectFill
        self.photo.clipsToBounds = true
        self.scroll.contentInsetAdjustmentBehavior = .never
        self.scroll.showsVerticalScrollIndicator = false
        self.scroll.alwaysBounceVertical = false
        for view in [self.photo, self.snow, self.scroll] {
            self.view.addSubview(view)
        }
        self.pet.layer.magnificationFilter = .nearest
        self.pet.contentMode = .scaleToFill
        PingoAssets.load("pingo-pixel", "png") { [weak self] picture in
            if let pose = picture.cropping(to: PingoUpdateScreen.pose) {
                self?.pet.image = UIImage(cgImage: pose)
            }
        }
        self.words.text = "У меня новое обновление!"
        self.words.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: 22, weight: .semibold), maximumPointSize: 34)
        self.words.accessibilityTraits = .header
        self.bubble.layer.cornerRadius = 22
        self.bubble.layer.cornerCurve = .continuous
        self.bubble.layer.addSublayer(self.tail)
        self.bubble.addSubview(self.words)

        self.heading.text = "Сборка \(self.build)"
        self.heading.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .systemFont(ofSize: 17, weight: .semibold), maximumPointSize: 28)
        self.text.text = "Поставьте её поверх этой, не удаляя PingoGram. Тогда чаты и настройки останутся."
        self.text.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 17), maximumPointSize: 28)
        for label in [self.words, self.heading, self.text] {
            label.numberOfLines = 0
        }
        self.updateButton.setTitle("Обновить", for: .normal)
        self.updateButton.setTitleColor(.white, for: .normal)
        self.updateButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        self.updateButton.layer.cornerRadius = 16
        self.updateButton.layer.cornerCurve = .continuous
        self.updateButton.addTarget(self, action: #selector(self.updatePressed), for: .touchUpInside)
        self.updateButton.addTarget(self, action: #selector(self.down), for: [.touchDown, .touchDragEnter])
        self.updateButton.addTarget(self, action: #selector(self.up), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        self.laterButton.setTitle("Позже", for: .normal)
        self.laterButton.titleLabel?.font = .systemFont(ofSize: 17)
        self.laterButton.addTarget(self, action: #selector(self.laterPressed), for: .touchUpInside)
        for view in [self.heading, self.text, self.updateButton, self.laterButton] {
            self.card.addSubview(view)
        }
        for view in [self.card, self.pet, self.bubble] {
            self.scroll.addSubview(view)
        }
        self.applyStyle()
    }

    override public func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        self.applyStyle()
        self.view.setNeedsLayout()
    }

    private func applyStyle() {
        let style = PingoStyle(isDark: self.traitCollection.userInterfaceStyle == .dark)
        self.view.backgroundColor = style.backdrop
        self.card.apply(style: style)
        self.bubble.backgroundColor = style.card
        self.tail.fillColor = style.card.cgColor
        for label in [self.words, self.heading, self.text] {
            label.textColor = style.text
        }
        // White words need a deeper blue than the one for links.
        self.updateButton.backgroundColor = color(0x0070d6)
        self.laterButton.tintColor = style.accent
        PingoAssets.photo("pingo-winter-\(style.suffix)") { [weak self] photo in
            self?.photo.image = photo
        }
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = self.view.bounds, insets = self.view.safeAreaInsets
        self.photo.frame = bounds
        self.snow.frame = bounds
        self.snow.update(size: bounds.size, style: PingoStyle(isDark: self.traitCollection.userInterfaceStyle == .dark))
        self.scroll.frame = bounds

        let width = min(bounds.width - insets.left - insets.right - 32, 420), x = floor((bounds.width - width) / 2), inner = width - 40
        func height(_ label: UILabel, _ width: CGFloat) -> CGFloat {
            return ceil(label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        }
        let headingHeight = height(self.heading, inner), textHeight = height(self.text, inner)
        self.heading.frame = CGRect(x: 20, y: 20, width: inner, height: headingHeight)
        self.text.frame = CGRect(x: 20, y: self.heading.frame.maxY + 4, width: inner, height: textHeight)
        self.place(self.updateButton, CGRect(x: 20, y: self.text.frame.maxY + 20, width: inner, height: 52))
        self.laterButton.frame = CGRect(x: 20, y: self.text.frame.maxY + 20 + 52 + 4, width: inner, height: 44)
        let cardHeight = self.laterButton.frame.maxY + 8

        let petSize = CGSize(width: PingoUpdateScreen.pose.width * PingoUpdateScreen.dot, height: PingoUpdateScreen.pose.height * PingoUpdateScreen.dot)
        let wordsSize = self.words.sizeThatFits(CGSize(width: width - 40, height: .greatestFiniteMagnitude))
        let bubbleSize = CGSize(width: ceil(wordsSize.width) + 40, height: ceil(wordsSize.height) + 28)
        let whole = insets.top + 24 + bubbleSize.height + 8 + petSize.height + cardHeight + max(insets.bottom, 16)
        // On a short screen or with large letters the page scrolls instead of being cut.
        let top = max(0, bounds.height - whole)
        self.scroll.contentSize = CGSize(width: bounds.width, height: max(whole, bounds.height))
        self.place(self.bubble, CGRect(x: floor((bounds.width - bubbleSize.width) / 2), y: top + insets.top + 24, width: bubbleSize.width, height: bubbleSize.height))
        self.words.frame = CGRect(x: 20, y: 14, width: bubbleSize.width - 40, height: bubbleSize.height - 28)
        let path = UIBezierPath(), middle = bubbleSize.width / 2
        path.move(to: CGPoint(x: middle - 11, y: bubbleSize.height - 1))
        path.addLine(to: CGPoint(x: middle, y: bubbleSize.height + 11))
        path.addLine(to: CGPoint(x: middle + 11, y: bubbleSize.height - 1))
        path.close()
        self.tail.path = path.cgPath
        let petTop = top + insets.top + 24 + bubbleSize.height + 8
        self.place(self.pet, CGRect(x: floor((bounds.width - petSize.width) / 2), y: petTop, width: petSize.width, height: petSize.height))
        self.place(self.card, CGRect(x: x, y: petTop + petSize.height, width: width, height: cardHeight))
    }

    /// Unlike `frame`, safe while the view is moving.
    private func place(_ view: UIView, _ frame: CGRect) {
        view.bounds = CGRect(origin: .zero, size: frame.size)
        view.center = CGPoint(x: frame.midX, y: frame.midY)
    }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.snow.setFalling(true)
    }

    override public func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        self.snow.setFalling(false)
    }

    /// He looks out from behind the card, and only then speaks.
    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard !self.hasEntered, !UIAccessibility.isReduceMotionEnabled else {
            return
        }
        self.hasEntered = true
        self.scroll.bringSubviewToFront(self.card)
        self.pet.transform = CGAffineTransform(translationX: 0, y: PingoUpdateScreen.pose.height * PingoUpdateScreen.dot)
        self.bubble.alpha = 0
        self.bubble.transform = CGAffineTransform(translationX: 0, y: 12).scaledBy(x: 0.92, y: 0.92)
        UIView.animate(withDuration: 0.3, delay: 0.25, options: [.curveEaseOut, .allowUserInteraction], animations: {
            self.pet.transform = .identity
        })
        UIView.animate(withDuration: 0.25, delay: 0.55, options: [.curveEaseOut, .allowUserInteraction], animations: {
            self.bubble.alpha = 1
            self.bubble.transform = .identity
        })
    }

    @objc private func updatePressed() {
        self.dismiss(animated: true) { self.update?() }
    }

    @objc private func laterPressed() {
        self.dismiss(animated: true) { self.later?() }
    }

    @objc private func down() {
        UIView.animate(withDuration: 0.12, delay: 0, options: .beginFromCurrentState) { self.updateButton.transform = CGAffineTransform(scaleX: 0.97, y: 0.97) }
    }

    @objc private func up() {
        UIView.animate(withDuration: 0.15, delay: 0, options: .beginFromCurrentState) { self.updateButton.transform = .identity }
    }
}
