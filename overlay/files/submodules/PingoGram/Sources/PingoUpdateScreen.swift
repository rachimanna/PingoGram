import UIKit

/// A small window over the chats when a newer PingoGram is out: Pingo stands on the snow and says so, and under him is
/// everything that was added and fixed.
public final class PingoUpdateScreen: UIViewController {
    /// Comes after the window is gone.
    public var update: (() -> Void)?
    public var later: (() -> Void)?

    private let card = UIView(), scene = UIView(), photo = UIImageView()
    private let ground = CAGradientLayer(), shade = CAGradientLayer(), pet = CALayer()
    private let heading = UILabel(), scroll = UIScrollView(), top = CAGradientLayer(), bottom = CAGradientLayer()
    private let rows: [Row]
    private let updateButton = UIButton(type: .custom), laterButton = UIButton(type: .custom)

    /// His poses in the picture: a hop, then looking around. It is the picture he walks with in the chat.
    private static let poses = PingoChatPet.poses, cell = PingoChatPet.cell, hop = 8 ..< 16, rest = 16 ..< 26
    /// Where the open snow begins in the photo, from its top.
    private static let horizon: CGFloat = 0.695

    /// One line of what is new, or the name of a list or of a part of it.
    private final class Row: UIView {
        enum Kind { case list, part, added, fixed }

        let kind: Kind
        private let icon = UIImageView(), dot = UIView(), title = UILabel(), text = UILabel()
        /// How many lines the list has; stands after its name.
        private let name: String, count: Int

        init(_ kind: Kind, _ title: String, text: String = "", icon: String = "", count: Int = 0) {
            self.kind = kind
            self.name = title
            self.count = count
            super.init(frame: .zero)
            let font: UIFont
            switch kind {
            case .list: font = .systemFont(ofSize: 17, weight: .bold)
            case .part, .added: font = .systemFont(ofSize: 15, weight: .semibold)
            case .fixed: font = .systemFont(ofSize: 15)
            }
            self.title.text = title
            self.text.text = text
            for (label, font) in [(self.title, font), (self.text, .systemFont(ofSize: 15))] {
                label.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: font, maximumPointSize: 28)
                label.numberOfLines = 0
                label.adjustsFontForContentSizeCategory = true
                self.addSubview(label)
            }
            if kind == .added {
                self.icon.image = Row.picture(icon)
                self.icon.contentMode = .center
                self.addSubview(self.icon)
            } else if kind == .fixed {
                self.dot.layer.cornerRadius = 2
                self.addSubview(self.dot)
            }
            self.isAccessibilityElement = true
            self.accessibilityLabel = title + (count > 0 ? ": \(count)" : "") + (text.isEmpty ? "" : ". \(text)")
            self.accessibilityTraits = kind == .list || kind == .part ? .header : .staticText
        }

        required init?(coder: NSCoder) { return nil }

        /// Apple has no ghost.
        private static func picture(_ name: String) -> UIImage? {
            guard name == "ghost" else {
                let shape = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
                return UIImage(systemName: name, withConfiguration: shape) ?? UIImage(systemName: "sparkles", withConfiguration: shape)
            }
            return UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { _ in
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
            case .list: return 20
            case .part: return 12
            case .added: return 10
            case .fixed: return 4
            }
        }

        func apply(behind: UIColor, strong: UIColor, soft: UIColor, accent: UIColor) {
            // Nothing shows through the lines, so there is nothing to mix while they move.
            for view in [self, self.title, self.text] {
                view.backgroundColor = behind
                view.isOpaque = true
            }
            self.title.textColor = self.kind == .fixed ? soft : strong
            self.text.textColor = soft
            self.icon.tintColor = accent
            self.dot.backgroundColor = accent
            if self.count > 0 {
                let title = NSMutableAttributedString(string: self.name, attributes: [.foregroundColor: strong])
                title.append(NSAttributedString(string: "  \(self.count)", attributes: [.foregroundColor: accent]))
                self.title.attributedText = title
            }
        }

        /// Counted once for a width: the window is laid out several times while it opens.
        func height(width: CGFloat) -> CGFloat {
            let size = self.traitCollection.preferredContentSizeCategory
            if let known = self.known, known.width == width, known.size == size {
                return known.height
            }
            let height = self.layOut(width: width)
            self.known = (width, size, height)
            return height
        }

        private var known: (width: CGFloat, size: UIContentSizeCategory, height: CGFloat)?

        private func layOut(width: CGFloat) -> CGFloat {
            let left: CGFloat = self.kind == .added ? 36 : (self.kind == .fixed ? 14 : 0)
            func height(_ label: UILabel) -> CGFloat {
                return label.text?.isEmpty == false ? ceil(label.sizeThatFits(CGSize(width: width - left, height: .greatestFiniteMagnitude)).height) : 0
            }
            let titleHeight = height(self.title), textHeight = height(self.text)
            self.title.frame = CGRect(x: left, y: 0, width: width - left, height: titleHeight)
            self.text.frame = CGRect(x: left, y: titleHeight, width: width - left, height: textHeight)
            self.icon.frame = CGRect(x: 0, y: 1, width: 24, height: 24)
            self.dot.frame = CGRect(x: 2, y: floor(self.title.font.lineHeight / 2) - 1, width: 4, height: 4)
            return titleHeight + textHeight
        }
    }

    public init(version: PingoUpdate.Version) {
        var rows: [Row] = []
        if let news = version.news {
            if !news.added.isEmpty {
                rows.append(Row(.list, "Добавилось"))
                rows += news.added.map { Row(.added, $0.title, text: $0.text, icon: $0.icon) }
            }
            if !news.fixed.isEmpty {
                rows.append(Row(.list, "Исправлено", count: news.fixed.reduce(0) { $0 + $1.what.count }))
                for part in news.fixed {
                    rows.append(Row(.part, part.about))
                    rows += part.what.map { Row(.fixed, $0) }
                }
            }
        }
        if rows.isEmpty {
            rows.append(Row(.added, "Чаты и настройки останутся", text: "Поставьте поверх этой версии, не удаляя PingoGram", icon: "checkmark.circle"))
        }
        self.rows = rows
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .overFullScreen
        self.modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { return nil }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override public var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        return self.traitCollection.userInterfaceIdiom == .pad ? .all : .portrait
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = color(0x050c1c, 0.5)
        self.view.accessibilityViewIsModal = true
        self.card.layer.cornerRadius = 28
        self.card.layer.cornerCurve = .continuous
        // Only the photo is cut round. A cut over the whole window would be made anew for every frame of the scrolling.
        self.scene.layer.cornerRadius = 28
        self.scene.layer.cornerCurve = .continuous
        self.scene.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        self.view.addSubview(self.card)

        self.scene.clipsToBounds = true
        self.photo.contentMode = .scaleToFill
        self.scene.addSubview(self.photo)
        self.shade.type = .radial
        self.shade.startPoint = CGPoint(x: 0.5, y: 0.5)
        self.shade.endPoint = CGPoint(x: 1, y: 1)
        self.pet.magnificationFilter = .nearest
        self.pet.contentsRect = PingoUpdateScreen.rect(PingoUpdateScreen.rest.lowerBound)
        PingoAssets.load("pingo-pixel", "png") { [weak self] picture in
            withoutAnimation { self?.pet.contents = picture }
        }
        for layer in [self.ground, self.shade, self.pet] {
            self.scene.layer.addSublayer(layer)
        }

        self.heading.text = "У меня новое обновление"
        self.heading.font = .systemFont(ofSize: 23, weight: .bold)
        self.heading.textAlignment = .center
        self.heading.adjustsFontSizeToFitWidth = true
        self.heading.minimumScaleFactor = 0.7
        self.heading.accessibilityTraits = .header

        self.scroll.contentInsetAdjustmentBehavior = .never
        self.scroll.showsVerticalScrollIndicator = true
        self.rows.forEach { self.scroll.addSubview($0) }

        self.updateButton.setTitle("Обновить", for: .normal)
        self.updateButton.setTitleColor(.white, for: .normal)
        self.updateButton.backgroundColor = color(0x0068cf)
        self.updateButton.addTarget(self, action: #selector(self.updatePressed), for: .touchUpInside)
        self.laterButton.setTitle("Позже", for: .normal)
        self.laterButton.addTarget(self, action: #selector(self.laterPressed), for: .touchUpInside)
        for button in [self.laterButton, self.updateButton] {
            button.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
            button.layer.cornerRadius = 24
            button.addTarget(self, action: #selector(self.down(_:)), for: [.touchDown, .touchDragEnter])
            button.addTarget(self, action: #selector(self.up(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        }
        for view in [self.scene, self.scroll, self.heading, self.laterButton, self.updateButton] {
            self.card.addSubview(view)
        }
        // The list melts away at both ends, so it is clear that it goes on. Two plain strips over it cost nothing, unlike
        // a mask.
        for edge in [self.top, self.bottom] {
            self.card.layer.addSublayer(edge)
        }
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
        let snow = isDark ? color(0x22335a) : color(0xeef2f9), strong = isDark ? UIColor.white : color(0x0b1a33)
        self.card.backgroundColor = snow
        self.heading.textColor = strong
        self.rows.forEach { $0.apply(behind: snow, strong: strong, soft: isDark ? color(0xb9c9e6) : color(0x47587a), accent: isDark ? color(0x7db8ff) : color(0x0062c4)) }
        self.laterButton.backgroundColor = isDark ? color(0x33487a) : color(0xd9e3f2)
        self.laterButton.setTitleColor(strong, for: .normal)
        self.scroll.indicatorStyle = isDark ? .white : .black
        withoutAnimation {
            self.top.colors = [snow.cgColor, snow.withAlphaComponent(0).cgColor]
            self.bottom.colors = [snow.withAlphaComponent(0).cgColor, snow.cgColor]
            self.ground.colors = [snow.withAlphaComponent(0).cgColor, snow.cgColor]
            let shade: UInt32 = isDark ? 0x060c1e : 0x345082
            self.shade.colors = [color(shade, isDark ? 0.55 : 0.38).cgColor, color(shade, 0).cgColor]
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
        let width = min(bounds.width - insets.left - insets.right - 32, 380), isSmall = bounds.height < 600
        let sceneHeight: CGFloat = isSmall ? 100 : 132, dot: CGFloat = isSmall ? 2 : 3
        let listTop = sceneHeight + 4 + 28 + 2, buttonsHeight: CGFloat = 12 + 48 + 16

        var y: CGFloat = 12
        for (i, row) in self.rows.enumerated() {
            y += i == 0 ? 0 : row.gap
            let rowHeight = row.height(width: width - 40)
            row.frame = CGRect(x: 20, y: y, width: width - 40, height: rowHeight)
            y += rowHeight
        }
        y += 20
        // Never taller than a hand's reach on a big phone, and never past the notch on a small one.
        let most = min(620, bounds.height - insets.top - insets.bottom - 32)
        let height = min(listTop + y + buttonsHeight, most), listHeight = height - listTop - buttonsHeight
        self.place(self.card, CGRect(x: floor((bounds.width - width) / 2), y: floor(insets.top + (bounds.height - insets.top - insets.bottom - height) / 2), width: width, height: height))
        self.scene.frame = CGRect(x: 0, y: 0, width: width, height: sceneHeight)
        self.heading.frame = CGRect(x: 16, y: sceneHeight + 4, width: width - 32, height: 28)
        self.scroll.frame = CGRect(x: 0, y: listTop, width: width, height: listHeight)
        self.scroll.contentSize = CGSize(width: width, height: y)
        self.scroll.alwaysBounceVertical = y > listHeight
        self.scroll.verticalScrollIndicatorInsets = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 2)
        let laterWidth = floor((width - 32 - 10) * 0.38), buttonsTop = height - 16 - 48
        self.place(self.laterButton, CGRect(x: 16, y: buttonsTop, width: laterWidth, height: 48))
        self.place(self.updateButton, CGRect(x: 16 + laterWidth + 10, y: buttonsTop, width: width - 32 - 10 - laterWidth, height: 48))

        // The photo is moved so that its open snow is where he stands.
        let feet = sceneHeight - 10, tall = width * 1704 / 786
        self.photo.frame = CGRect(x: 0, y: feet - 6 * dot - tall * PingoUpdateScreen.horizon, width: width, height: tall)
        withoutAnimation {
            self.top.frame = CGRect(x: 0, y: listTop, width: width, height: 14)
            self.bottom.frame = CGRect(x: 0, y: listTop + listHeight - 24, width: width, height: 24)
            self.ground.frame = CGRect(x: 0, y: sceneHeight - 22, width: width, height: 22)
            self.shade.frame = CGRect(x: width / 2 - 9 * dot, y: feet - 1.6 * dot, width: 20 * dot, height: 3.4 * dot)
            self.pet.bounds = CGRect(x: 0, y: 0, width: PingoUpdateScreen.cell.width * dot, height: PingoUpdateScreen.cell.height * dot)
            self.pet.position = CGPoint(x: width / 2, y: feet - self.pet.bounds.height / 2 + 1)
        }
    }

    /// Unlike `frame`, safe while the view is moving.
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

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if animated && !UIAccessibility.isReduceMotionEnabled {
            self.card.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
            UIView.animate(withDuration: 0.28, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                self.card.transform = .identity
            }
        }
    }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.lookAround()
        if !UIAccessibility.isReduceMotionEnabled {
            // One hop hello, over the calm poses.
            self.pet.add(self.poses(PingoUpdateScreen.hop, step: 0.11), forKey: "hop")
        }
        if self.scroll.contentSize.height > self.scroll.bounds.height {
            self.scroll.flashScrollIndicators()
        }
    }

    /// The system plays it by itself. It can stop in the background, so it is asked for again.
    @objc private func lookAround() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.lookAround() }
            return
        }
        guard self.viewIfLoaded?.window != nil else {
            return
        }
        if UIAccessibility.isReduceMotionEnabled {
            self.pet.removeAllAnimations()
        } else if self.pet.animation(forKey: "rest") == nil {
            let rest = self.poses(PingoUpdateScreen.rest, step: 0.3)
            rest.repeatCount = .infinity
            rest.isRemovedOnCompletion = false
            rest.calm()
            self.pet.add(rest, forKey: "rest")
        }
    }

    override public func accessibilityPerformEscape() -> Bool {
        self.laterPressed()
        return true
    }

    @objc private func updatePressed() {
        self.dismiss(animated: true) { self.update?() }
    }

    @objc private func laterPressed() {
        self.dismiss(animated: true) { self.later?() }
    }

    @objc private func down(_ button: UIButton) {
        UIView.animate(withDuration: 0.12, delay: 0, options: .beginFromCurrentState) { button.transform = CGAffineTransform(scaleX: 0.97, y: 0.97) }
    }

    @objc private func up(_ button: UIButton) {
        UIView.animate(withDuration: 0.15, delay: 0, options: .beginFromCurrentState) { button.transform = .identity }
    }
}
