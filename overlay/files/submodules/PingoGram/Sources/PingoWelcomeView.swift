import UIKit

/// The first screen of a new install: real nature photos, Pingo's logo flies in, two languages.
public final class PingoWelcomeView: UIView {
    public var start: ((_ languageCode: String) -> Void)?

    private static let photos = 5
    private let back = UIImageView(), front = UIImageView()
    private let shade = CAGradientLayer()
    private let stage = UIView()
    private let logo = UIImageView(image: PingoAssets.image("pingo-logo", "png"))
    private let hello = UILabel(), name = UILabel(), notice = UILabel()
    private let russian = UIButton(type: .custom), english = UIButton(type: .custom)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var index = 1
    private var timer: Timer?
    private var hasEntered = false

    override public init(frame: CGRect) {
        super.init(frame: frame)
        self.backgroundColor = color(0x0a0f1c)
        self.clipsToBounds = true
        for view in [self.back, self.front] {
            view.contentMode = .scaleAspectFill
            view.clipsToBounds = true
            self.addSubview(view)
        }
        self.shade.colors = [color(0x060c18, 0.3).cgColor, color(0x060c18, 0.34).cgColor, color(0x060c18, 0.1).cgColor, color(0x060c18, 0.5).cgColor]
        self.shade.locations = [0, 0.48, 0.66, 1]
        self.layer.addSublayer(self.shade)

        var depth = CATransform3DIdentity
        depth.m34 = -1 / 900
        self.stage.layer.sublayerTransform = depth
        self.addSubview(self.stage)
        self.logo.layer.cornerRadius = 32
        self.logo.layer.cornerCurve = .continuous
        self.logo.clipsToBounds = true
        self.logo.isUserInteractionEnabled = true
        self.logo.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.logoTapped)))
        self.stage.addSubview(self.logo)

        self.hello.text = "Добро пожаловать,"
        self.hello.font = .systemFont(ofSize: 22, weight: .medium)
        self.name.text = "я PingoGram"
        self.name.font = .systemFont(ofSize: 36, weight: .bold)
        self.name.accessibilityTraits = .header
        for label in [self.hello, self.name] {
            label.textColor = .white
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            self.addSubview(label)
        }
        // People have to know about the badge before they sign in.
        self.notice.text = "Пользователи PingoGram увидят\nзначок в вашем профиле\nPingoGram users will see a badge in your profile"
        self.notice.font = .systemFont(ofSize: 12, weight: .medium)
        self.notice.textColor = .white
        self.notice.layer.shadowOpacity = 0.7
        self.notice.layer.shadowRadius = 3
        self.notice.layer.shadowOffset = .zero
        self.notice.textAlignment = .center
        self.notice.numberOfLines = 0
        self.addSubview(self.notice)
        self.russian.setTitle("Продолжить на русском", for: .normal)
        self.russian.setTitleColor(.black, for: .normal)
        self.russian.backgroundColor = .white
        self.russian.accessibilityIdentifier = "Auth.Welcome.StartButton"
        self.english.setTitle("Continue in English", for: .normal)
        self.english.setTitleColor(.white, for: .normal)
        self.english.accessibilityLanguage = "en"
        self.english.backgroundColor = UIColor(white: 1, alpha: 0.23)
        self.english.layer.borderWidth = 1
        self.english.layer.borderColor = UIColor(white: 1, alpha: 0.3).cgColor
        for button in [self.russian, self.english] {
            button.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
            button.layer.cornerRadius = 27
            button.addTarget(self, action: #selector(self.pressed(_:)), for: .touchUpInside)
            button.addTarget(self, action: #selector(self.down(_:)), for: [.touchDown, .touchDragEnter])
            button.addTarget(self, action: #selector(self.up(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
            self.addSubview(button)
        }
        self.spinner.color = .white
        self.addSubview(self.spinner)
        self.back.image = PingoAssets.image("pingo-nature-1", "jpg")
        self.front.alpha = 0
    }

    required init?(coder: NSCoder) { return nil }

    deinit {
        self.timer?.invalidate()
    }

    /// While the chosen language is downloading.
    public var isBusy = false {
        didSet {
            for button in [self.russian, self.english] {
                button.isEnabled = !self.isBusy
                button.alpha = self.isBusy ? 0.6 : 1
            }
            if self.isBusy { self.spinner.startAnimating() } else { self.spinner.stopAnimating() }
        }
    }

    public func setVisible(_ visible: Bool) {
        self.timer?.invalidate()
        self.timer = nil
        guard visible else {
            return
        }
        if !self.hasEntered {
            self.hasEntered = true
            self.enter()
        }
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.nextPhoto() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The pressed button, for the next screen to grow its own out of.
    public private(set) var pressedButton: (frame: CGRect, title: String) = (.zero, "")

    /// Pictures of the logo and of all the rest, for the next screen to fade out. The rest is taller than the screen,
    /// because it leaves upwards.
    public func leavingViews() -> (logo: UIView, rest: UIView) {
        let rest = UIView(frame: self.bounds)
        rest.isUserInteractionEnabled = false
        let photo = UIImageView(image: self.front.alpha > 0.5 ? self.front.image : self.back.image)
        photo.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        photo.frame = CGRect(x: 0, y: 0, width: self.bounds.width, height: self.bounds.height + 140)
        let shade = CAGradientLayer()
        shade.colors = self.shade.colors
        shade.locations = self.shade.locations
        shade.frame = photo.bounds
        photo.layer.addSublayer(shade)
        rest.addSubview(photo)
        for view in [self.hello, self.name, self.notice, self.russian, self.english] {
            if let copy = view.snapshotView(afterScreenUpdates: false) {
                copy.frame = view.frame
                rest.addSubview(copy)
            }
        }
        let logo = UIImageView(image: self.logo.image)
        logo.frame = self.logo.frame
        logo.layer.cornerRadius = self.logo.layer.cornerRadius
        logo.layer.cornerCurve = .continuous
        logo.clipsToBounds = true
        return (logo, rest)
    }

    public func update(size: CGSize, insets: UIEdgeInsets) {
        let bounds = CGRect(origin: .zero, size: size)
        self.back.frame = bounds
        self.front.frame = bounds
        withoutAnimation { self.shade.frame = bounds }
        self.stage.frame = bounds
        let width = min(size.width - insets.left - insets.right - 48, 420)
        let x = insets.left + floor((size.width - insets.left - insets.right - width) / 2)
        let isLow = size.height < 720
        let side: CGFloat = isLow ? 112 : 138
        let top = insets.top + (isLow ? 40 : floor((size.height - insets.top) * 0.1))
        self.logo.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        self.logo.center = CGPoint(x: x + width / 2, y: top + side / 2)
        self.setFrame(self.hello, CGRect(x: x, y: top + side + 22, width: width, height: 28))
        self.setFrame(self.name, CGRect(x: x, y: top + side + 54, width: width, height: 44))
        let bottom = size.height - max(insets.bottom, 20) - 12
        self.setFrame(self.english, CGRect(x: x, y: bottom - 54, width: width, height: 54))
        self.setFrame(self.russian, CGRect(x: x, y: bottom - 54 - 12 - 54, width: width, height: 54))
        let notice = ceil(self.notice.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        self.setFrame(self.notice, CGRect(x: x, y: bottom - 54 - 12 - 54 - 14 - notice, width: width, height: notice))
        self.spinner.center = CGPoint(x: x + width / 2, y: bottom - 54 - 12 - 54 - 14 - notice - 26)
    }

    /// Unlike `frame`, safe while the view is scaled by a press.
    private func setFrame(_ view: UIView, _ frame: CGRect) {
        view.bounds = CGRect(origin: .zero, size: frame.size)
        view.center = CGPoint(x: frame.midX, y: frame.midY)
    }

    private func nextPhoto() {
        guard self.window != nil else {
            return
        }
        self.index = self.index % PingoWelcomeView.photos + 1
        PingoAssets.photo("pingo-nature-\(self.index)") { [weak self] photo in
            guard let self else {
                return
            }
            self.front.image = photo
            UIView.animate(withDuration: 1.6, delay: 0, options: [.curveEaseInOut, .allowUserInteraction], animations: {
                self.front.alpha = 1
            }, completion: { _ in
                self.back.image = self.front.image
                self.front.alpha = 0
                self.front.image = nil
            })
        }
    }

    private func enter() {
        guard !UIAccessibility.isReduceMotionEnabled else {
            return
        }
        self.flyIn()
        for (view, delay) in [(self.hello as UIView, 1.15), (self.name, 1.3), (self.notice, 1.5), (self.russian, 1.6), (self.english, 1.7)] {
            view.alpha = 0
            view.transform = CGAffineTransform(translationX: 0, y: 26)
            UIView.animate(withDuration: 0.7, delay: delay, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: [.allowUserInteraction], animations: {
                view.alpha = 1
                view.transform = .identity
            })
        }
    }

    private func flyIn() {
        let layer = self.logo.layer
        layer.removeAllAnimations()
        var from = CATransform3DMakeTranslation(-230, 170, -260)
        from = CATransform3DRotate(from, 68 * .pi / 180, 0, 1, 0)
        from = CATransform3DRotate(from, -18 * .pi / 180, 1, 0, 0)
        from = CATransform3DRotate(from, -20 * .pi / 180, 0, 0, 1)
        let fly = CABasicAnimation(keyPath: "transform")
        fly.fromValue = NSValue(caTransform3D: from)
        fly.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        fly.duration = 1.3
        fly.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.1, 0.36, 1)
        let show = CABasicAnimation(keyPath: "opacity")
        show.fromValue = 0
        show.toValue = 1
        show.duration = 0.3
        layer.add(fly, forKey: "fly")
        layer.add(show, forKey: "show")
    }

    @objc private func logoTapped() {
        if !UIAccessibility.isReduceMotionEnabled {
            self.flyIn()
        }
    }

    @objc private func pressed(_ button: UIButton) {
        self.pressedButton = (CGRect(x: button.center.x - button.bounds.width / 2, y: button.center.y - button.bounds.height / 2, width: button.bounds.width, height: button.bounds.height), button.title(for: .normal) ?? "")
        self.start?(button === self.russian ? "ru" : "en")
    }

    @objc private func down(_ button: UIButton) {
        UIView.animate(withDuration: 0.15) { button.transform = CGAffineTransform(scaleX: 0.97, y: 0.97) }
    }

    @objc private func up(_ button: UIButton) {
        UIView.animate(withDuration: 0.15) { button.transform = .identity }
    }
}
