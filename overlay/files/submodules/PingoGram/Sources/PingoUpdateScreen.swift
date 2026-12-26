import UIKit

/// The whole screen when a newer PingoGram is out: Pingo has walked over the snow to say so, and what is new stands on
/// the same snow under him.
public final class PingoUpdateScreen: UIViewController {
    /// Comes after the screen is gone.
    public var update: (() -> Void)?
    public var later: (() -> Void)?

    private let photo = UIImageView(), snow = PingoSnowView(.page), scroll = UIScrollView()
    private let sky = CAGradientLayer(), ground = CAGradientLayer(), shade = CAGradientLayer(), tracks = CAShapeLayer(), pet = CALayer()
    private let heading = UILabel()
    private let rows: [Row]
    /// The buttons stay in place while a long list goes under them.
    private let bar = UIView(), barEdge = CAGradientLayer()
    private let updateButton = UIButton(type: .custom), laterButton = UIButton(type: .system)

    /// His poses in the picture: a hop, then looking around.
    private static let poses = 26, cell = CGSize(width: 42, height: 36), hop = 8 ..< 16, rest = 16 ..< 26
    /// How tall he is himself, in his own pixels.
    private static let tall: CGFloat = 30
    /// Where the open snow begins in the photo, from its top.
    private static let horizon: CGFloat = 0.695

    /// One line of what is new, or the name of a list.
    private final class Row: UIView {
        enum Kind { case name, added, fixed }

        let kind: Kind
        let icon = UIImageView(), title = UILabel(), text = UILabel()

        init(_ kind: Kind, _ title: String, text: String = "", icon: String = "checkmark") {
            self.kind = kind
            super.init(frame: .zero)
            self.icon.image = Row.picture(icon, size: kind == .added ? 21 : 16)
            self.icon.contentMode = .center
            self.icon.isHidden = kind == .name
            let font: UIFont
            switch kind {
            case .name: font = .systemFont(ofSize: 20, weight: .bold)
            case .added: font = .systemFont(ofSize: 17, weight: .semibold)
            case .fixed: font = .systemFont(ofSize: 17)
            }
            self.title.text = title
            self.title.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: font, maximumPointSize: 30)
            self.text.text = text
            self.text.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15), maximumPointSize: 25)
            for label in [self.title, self.text] {
                label.numberOfLines = 0
                self.addSubview(label)
            }
            self.addSubview(self.icon)
            self.isAccessibilityElement = true
            self.accessibilityLabel = text.isEmpty ? title : "\(title). \(text)"
            self.accessibilityTraits = kind == .name ? .header : .staticText
        }

        required init?(coder: NSCoder) { return nil }

        /// Apple has no ghost.
        private static func picture(_ name: String, size: CGFloat) -> UIImage? {
            guard name == "ghost" else {
                let shape = UIImage.SymbolConfiguration(pointSize: size, weight: .regular)
                return UIImage(systemName: name, withConfiguration: shape) ?? UIImage(systemName: "sparkles", withConfiguration: shape)
            }
            return UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { context in
                context.cgContext.scaleBy(x: 26 / 24, y: 26 / 24)
                let body = UIBezierPath()
                body.move(to: CGPoint(x: 5, y: 20))
                body.addLine(to: CGPoint(x: 5, y: 10.5))
                body.addArc(withCenter: CGPoint(x: 12, y: 10.5), radius: 7, startAngle: .pi, endAngle: 0, clockwise: true)
                for (x, y) in [(19, 20), (16.6, 18.2), (14.3, 20), (12, 18.2), (9.7, 20), (7.4, 18.2)] as [(CGFloat, CGFloat)] {
                    body.addLine(to: CGPoint(x: x, y: y))
                }
                body.close()
                body.lineWidth = 1.7
                body.lineJoinStyle = .round
                UIColor.black.set()
                body.stroke()
                for x in [9.6, 14.4] as [CGFloat] {
                    UIBezierPath(ovalIn: CGRect(x: x - 1.2, y: 9.4, width: 2.4, height: 2.4)).fill()
                }
            }.withRenderingMode(.alwaysTemplate)
        }

        /// The space over it.
        var gap: CGFloat {
            switch self.kind {
            case .name: return 22
            case .added: return 12
            case .fixed: return 8
            }
        }

        func layOut(width: CGFloat, isShort: Bool) -> CGFloat {
            let left: CGFloat = self.kind == .name ? 0 : 42
            func height(_ label: UILabel) -> CGFloat {
                return ceil(label.sizeThatFits(CGSize(width: width - left, height: .greatestFiniteMagnitude)).height)
            }
            let hasText = !isShort && self.text.text?.isEmpty == false
            let titleHeight = height(self.title), textHeight = hasText ? height(self.text) : 0
            self.title.frame = CGRect(x: left, y: 0, width: width - left, height: titleHeight)
            self.text.isHidden = !hasText
            self.text.frame = CGRect(x: left, y: titleHeight, width: width - left, height: textHeight)
            let whole = titleHeight + textHeight
            self.icon.frame = CGRect(x: 0, y: floor((min(whole, 44) - 28) / 2), width: 28, height: 28)
            return whole
        }
    }

    public init(version: PingoUpdate.Version) {
        var rows: [Row] = []
        if let news = version.news, !news.added.isEmpty || !news.fixed.isEmpty {
            if !news.added.isEmpty {
                rows.append(Row(.name, "Добавилось"))
                rows += news.added.map { Row(.added, $0.title, text: $0.text, icon: $0.icon) }
            }
            if !news.fixed.isEmpty {
                rows.append(Row(.name, "Исправлено"))
                rows += news.fixed.map { Row(.fixed, $0) }
            }
        } else {
            rows.append(Row(.added, "Чаты и настройки останутся", text: "Поставьте поверх этой версии, не удаляя PingoGram", icon: "checkmark.circle"))
        }
        self.rows = rows
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .fullScreen
        self.modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { return nil }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override public var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        return self.traitCollection.userInterfaceIdiom == .pad ? .all : .portrait
    }

    /// The title stands on a dark sky in both looks.
    override public var preferredStatusBarStyle: UIStatusBarStyle {
        return .lightContent
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        self.scroll.contentInsetAdjustmentBehavior = .never
                self.scroll.alwaysBounceVertical = false
        self.photo.contentMode = .scaleToFill
        self.shade.type = .radial
        self.shade.startPoint = CGPoint(x: 0.5, y: 0.5)
        self.shade.endPoint = CGPoint(x: 1, y: 1)
        self.pet.magnificationFilter = .nearest
        self.pet.contentsRect = PingoUpdateScreen.rect(PingoUpdateScreen.rest.lowerBound)
        PingoAssets.load("pingo-pixel", "png") { [weak self] picture in
            withoutAnimation { self?.pet.contents = picture }
        }
        self.view.addSubview(self.scroll)
        self.scroll.addSubview(self.photo)
        for layer in [self.ground, self.sky, self.tracks, self.shade, self.pet] {
            self.scroll.layer.addSublayer(layer)
        }

        self.heading.text = "У меня новое обновление"
        self.heading.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 36, weight: .bold), maximumPointSize: 46)
        self.heading.textColor = .white
        self.heading.textAlignment = .center
        self.heading.numberOfLines = 0
        self.heading.accessibilityTraits = .header
        self.scroll.addSubview(self.heading)
        self.rows.forEach { self.scroll.addSubview($0) }

        self.updateButton.setTitle("Обновить", for: .normal)
        self.updateButton.setTitleColor(.white, for: .normal)
        self.updateButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        self.updateButton.backgroundColor = color(0x0068cf)
        self.updateButton.layer.cornerRadius = 26
        self.updateButton.addTarget(self, action: #selector(self.updatePressed), for: .touchUpInside)
        self.updateButton.addTarget(self, action: #selector(self.down), for: [.touchDown, .touchDragEnter])
        self.updateButton.addTarget(self, action: #selector(self.up), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        self.laterButton.setTitle("Позже", for: .normal)
        self.laterButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .medium)
        self.laterButton.addTarget(self, action: #selector(self.laterPressed), for: .touchUpInside)
        self.bar.layer.addSublayer(self.barEdge)
        self.bar.addSubview(self.updateButton)
        self.bar.addSubview(self.laterButton)
        self.view.addSubview(self.snow)
        self.view.addSubview(self.bar)

        for name in [UIApplication.didBecomeActiveNotification, UIAccessibility.reduceMotionStatusDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(self.lookAround), name: name, object: nil)
        }
        self.applyStyle()
    }

    override public func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        self.applyStyle()
        self.view.setNeedsLayout()
    }

    private func applyStyle() {
        let isDark = self.traitCollection.userInterfaceStyle == .dark
        let snow = isDark ? color(0x22335a) : color(0xeef2f9), accent = isDark ? color(0x7db8ff) : color(0x0062c4)
        self.view.backgroundColor = snow
        self.bar.backgroundColor = snow
        for row in self.rows {
            row.icon.tintColor = accent
            row.title.textColor = isDark ? .white : color(0x0b1a33)
            row.text.textColor = isDark ? color(0xb9c9e6) : color(0x47587a)
        }
        self.laterButton.tintColor = accent
        withoutAnimation {
            self.barEdge.colors = [snow.withAlphaComponent(0).cgColor, snow.cgColor]
            self.ground.colors = [snow.withAlphaComponent(0).cgColor, snow.cgColor]
            self.sky.colors = [color(0x0a1c40, isDark ? 0.4 : 0.45).cgColor, color(0x0a1c40, 0).cgColor]
            let shade: UInt32 = isDark ? 0x060c1e : 0x345082
            self.shade.colors = [color(shade, isDark ? 0.55 : 0.38).cgColor, color(shade, 0).cgColor]
            self.tracks.fillColor = (isDark ? color(0x131f3d) : color(0x9db1cf, 0.9)).cgColor
        }
        PingoAssets.photo("pingo-winter-\(isDark ? "dark" : "light")") { [weak self] photo in
            self?.photo.image = photo
        }
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = self.view.bounds, insets = self.view.safeAreaInsets
        guard bounds.width > 0 else {
            return
        }
        self.scroll.frame = bounds
        self.snow.frame = bounds
        self.snow.update(size: bounds.size, style: PingoStyle(isDark: self.traitCollection.userInterfaceStyle == .dark))

        let width = min(bounds.width - insets.left - insets.right - 48, 400), x = floor((bounds.width - width) / 2)
        let headingHeight = ceil(self.heading.sizeThatFits(CGSize(width: min(width, 300), height: .greatestFiniteMagnitude)).height)
        let headingTop = insets.top + (bounds.height < 700 ? 8 : 24), bottom = max(insets.bottom, 16)
        let barHeight = 52 + 4 + 44 + bottom
        // On a short screen Pingo gets smaller and only the names of what is new stay. A long list scrolls.
        var dot: CGFloat = 5, heights: [CGFloat] = [], low: CGFloat = 0, whole: CGFloat = 0
        for (size, isShort) in [(5, false), (4, false), (4, true), (3, true), (4, false)] as [(CGFloat, Bool)] {
            dot = size
            heights = self.rows.map { $0.layOut(width: width, isShort: isShort) }
            low = heights.reduce(0, +) + self.rows.dropFirst().reduce(0) { $0 + $1.gap } + 24 + barHeight
            whole = headingTop + headingHeight + 12 + PingoUpdateScreen.tall * dot + 32 + low
            if whole <= bounds.height {
                break
            }
        }
        let height = max(whole, bounds.height)
        self.scroll.contentSize = CGSize(width: bounds.width, height: height)
        self.heading.frame = CGRect(x: floor((bounds.width - min(width, 300)) / 2), y: headingTop, width: min(width, 300), height: headingHeight)

        let feet = height - low - 32, line = feet - 7 * dot, middle = bounds.width / 2
        var y = height - low
        for (i, row) in self.rows.enumerated() {
            y += i == 0 ? 0 : row.gap
            row.frame = CGRect(x: x, y: y, width: width, height: heights[i])
            y += heights[i]
        }
        self.bar.frame = CGRect(x: 0, y: bounds.height - barHeight, width: bounds.width, height: barHeight)
        self.scroll.verticalScrollIndicatorInsets.bottom = barHeight
        self.place(self.updateButton, CGRect(x: x, y: 0, width: width, height: 52))
        self.laterButton.frame = CGRect(x: x, y: 52 + 4, width: width, height: 44)

        // The photo is moved so that its open snow is where he stands, and is never smaller than the screen.
        let shape: CGFloat = 1704.0 / 786.0, tall = max(bounds.width * shape, line / PingoUpdateScreen.horizon)
        self.photo.frame = CGRect(x: (bounds.width - tall / shape) / 2, y: line - tall * PingoUpdateScreen.horizon, width: tall / shape, height: tall)
        withoutAnimation {
            self.barEdge.frame = CGRect(x: 0, y: -24, width: bounds.width, height: 24)
            self.sky.frame = CGRect(x: 0, y: 0, width: bounds.width, height: line * 0.8)
            self.ground.frame = CGRect(x: 0, y: line + 30, width: bounds.width, height: max(0, max(height, self.photo.frame.maxY) - line - 30))
            self.ground.locations = [0, NSNumber(value: Double(90 / max(90, self.ground.frame.height)))]
            self.shade.frame = CGRect(x: middle - 9 * dot, y: feet - 1.6 * dot, width: 20 * dot, height: 3.4 * dot)
            self.pet.bounds = CGRect(x: 0, y: 0, width: PingoUpdateScreen.cell.width * dot, height: PingoUpdateScreen.cell.height * dot)
            self.pet.position = CGPoint(x: middle, y: feet - self.pet.bounds.height / 2 + 1)
            self.tracks.path = self.path(from: CGPoint(x: middle + min(bounds.width / 2, 260) * 0.72, y: line + 3), to: CGPoint(x: middle + 5 * dot, y: feet - 1))
        }
    }

    /// His steps over the snow: far ones are smaller and closer together.
    private func path(from start: CGPoint, to end: CGPoint) -> CGPath {
        let path = CGMutablePath(), count = 9
        for i in 0 ..< count - 1 {
            let t = CGFloat(i) / CGFloat(count - 1), way = pow(t, 1.7), size = 0.22 + 0.78 * way
            let x = start.x + (end.x - start.x) * way + sin(t * 3.1) * 26 + (i % 2 == 0 ? 5 : -5) * size
            let y = start.y + (end.y - start.y) * way
            path.addEllipse(in: CGRect(x: x - 5 * size, y: y - 2.3 * size, width: 10 * size, height: 4.6 * size))
        }
        return path
    }

    /// Unlike `frame`, safe while the view is pressed.
    private func place(_ view: UIView, _ frame: CGRect) {
        view.bounds = CGRect(origin: .zero, size: frame.size)
        view.center = CGPoint(x: frame.midX, y: frame.midY)
    }

    private static func rect(_ pose: Int) -> CGRect {
        return CGRect(x: CGFloat(pose) / CGFloat(self.poses), y: 0, width: 1 / CGFloat(self.poses), height: 1)
    }

    private func poses(_ range: Range<Int>, step: CFTimeInterval) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "contentsRect")
        animation.values = range.map { NSValue(cgRect: PingoUpdateScreen.rect($0)) }
        animation.calculationMode = .discrete
        animation.duration = Double(range.count) * step
        return animation
    }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.snow.setFalling(true)
        self.lookAround()
        if !UIAccessibility.isReduceMotionEnabled {
            // One hop hello, over the calm poses.
            self.pet.add(self.poses(PingoUpdateScreen.hop, step: 0.11), forKey: "hop")
        }
    }

    override public func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        self.snow.setFalling(false)
        self.pet.removeAllAnimations()
    }

    /// The system plays it by itself. It can stop in the background, so it is asked for again.
    @objc private func lookAround() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.viewIfLoaded?.window != nil else {
                return
            }
            if UIAccessibility.isReduceMotionEnabled {
                self.pet.removeAllAnimations()
            } else if self.pet.animation(forKey: "rest") == nil {
                let rest = self.poses(PingoUpdateScreen.rest, step: 0.3)
                rest.repeatCount = .infinity
                rest.isRemovedOnCompletion = false
                // Under the hop, which was added first.
                let hop = self.pet.animation(forKey: "hop")
                self.pet.add(rest, forKey: "rest")
                if let hop {
                    self.pet.add(hop, forKey: "hop")
                }
            }
        }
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
