import UIKit

/// How the badge behind the camera cutout looks. The numbers are kept in the settings file.
enum PingoBadge: UInt32, CaseIterable {
    case classic = 0
    case glass = 1
    case pingo = 2
    case snow = 3

    static let changed = Notification.Name("PingoBadgeChanged")

    var title: String {
        switch self {
        case .classic: return "Классика"
        case .glass: return "Стекло"
        case .pingo: return "Пинго"
        case .snow: return "Снег"
        }
    }

    static var current: PingoBadge {
        get { return PingoCore.shared.flatMap { PingoBadge(rawValue: $0.badge) } ?? .classic }
        set {
            PingoCore.shared?.badge = newValue.rawValue
            NotificationCenter.default.post(name: PingoBadge.changed, object: nil)
        }
    }
}

/// The badge itself, for one cutout or the other. Nothing of it reaches past the cutout, not even a shadow.
final class PingoBadgeCapsule: UIView {
    private let plate = CAGradientLayer()
    private let mark = UIImageView()
    private let label = UILabel()
    private let cap = UIImageView()
    private(set) var badge: PingoBadge?
    private var isDark = false
    /// The snow in `cap`: each cutout has its own.
    private var capName = ""

    init() {
        super.init(frame: .zero)
        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.plate.cornerCurve = .continuous
        self.layer.addSublayer(self.plate)
        self.label.text = "PingoGram"
        for view in [self.mark, self.label, self.cap] {
            self.addSubview(view)
        }
    }

    required init?(coder: NSCoder) { return nil }

    func update(_ badge: PingoBadge, isDark: Bool) {
        guard badge != self.badge || isDark != self.isDark else {
            return
        }
        if badge != self.badge {
            self.badge = badge
            if badge == .pingo {
                // Standing still, cut out of the picture with all his poses.
                self.mark.image = PingoAssets.image("pingo-pixel", "png")?.cgImage?.cropping(to: CGRect(x: 16 * 42 + 13, y: 6, width: 24, height: 30)).map { UIImage(cgImage: $0) }
                self.mark.contentMode = .scaleToFill
            } else {
                self.mark.image = PingoAssets.image("pingo-mark@3x", "png")?.withRenderingMode(.alwaysTemplate)
                self.mark.contentMode = .scaleAspectFit
            }
            self.cap.isHidden = badge != .snow
        }
        self.isDark = isDark
        let ink: UIColor, colors: [UIColor], edge: UIColor?
        switch badge {
        case .classic:
            ink = isDark ? .black : .white
            colors = isDark ? [.white, .white] : [.black, .black]
            edge = nil
        case .glass:
            ink = isDark ? .white : color(0x0b1a2a)
            colors = isDark ? [color(0x707074, 0.94), color(0x38383b, 0.9), color(0x4e4e52, 0.94)] : [color(0xffffff, 0.96), color(0xdce9f6, 0.92), color(0xffffff, 0.96)]
            edge = isDark ? color(0xffffff, 0.6) : color(0x7896b9, 0.55)
        case .pingo:
            ink = color(0x0d2c47)
            colors = [color(0xbfe0f7), color(0xbfe0f7)]
            edge = nil
        case .snow:
            ink = .white
            colors = [color(0x1c5486), color(0x1c5486)]
            edge = nil
        }
        self.mark.tintColor = ink
        self.label.textColor = ink
        withoutAnimation {
            self.plate.colors = colors.map { $0.cgColor }
            self.plate.borderColor = edge?.cgColor
            self.plate.borderWidth = edge == nil ? 0 : 2 / UIScreen.main.scale
        }
        self.setNeedsLayout()
    }

    /// Its frame in a window `width` wide, for a cutout that starts at `top`: 37 points of an island or 30 of a notch.
    func place(width: CGFloat, top: CGFloat, isIsland: Bool) {
        let size = isIsland ? CGSize(width: 122, height: 35) : CGSize(width: self.badge == .pingo ? 110 : 98, height: self.badge == .pingo ? 26 : 25)
        self.frame = CGRect(x: (width - size.width) / 2, y: top + 1, width: size.width, height: size.height)
        self.setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = self.bounds.width, isIsland = self.bounds.height > 30
        var body = self.bounds, room = self.bounds
        if self.badge == .snow {
            // The drift takes the top four points, and the words keep clear of it.
            body = CGRect(x: 0, y: 4, width: width, height: self.bounds.height - (isIsland ? 4 : 2))
            room = CGRect(x: 0, y: 8, width: width, height: body.maxY - 8)
            let name = isIsland ? "pingo-cap-140-16@3x" : "pingo-cap-100-16@3x"
            if name != self.capName {
                self.capName = name
                self.cap.image = PingoAssets.image(name, "png")
            }
            if let picture = self.cap.image?.size, picture.width > 0 {
                let capWidth = width + 6, capHeight = picture.height * capWidth / picture.width
                self.cap.frame = CGRect(x: -3, y: body.minY - capHeight * (isIsland ? 0.27 : 0.297), width: capWidth, height: capHeight)
            }
        }
        withoutAnimation {
            self.plate.frame = body
            self.plate.cornerRadius = body.height / 2
        }
        self.label.font = .systemFont(ofSize: isIsland ? 14 : 11.5, weight: .bold)
        var markSize = CGSize(width: room.height * 0.69 * 0.83, height: room.height * 0.69), gap: CGFloat = isIsland ? 6 : 4
        if self.badge == .pingo {
            // One of his pixels is three of the screen's on an island and two on a notch.
            let dot: CGFloat = isIsland ? 1 : 2.0 / 3.0
            markSize = CGSize(width: 24 * dot, height: 30 * dot)
            gap = 4
            self.mark.layer.magnificationFilter = isIsland || UIScreen.main.scale >= 3 ? .nearest : .linear
        }
        let labelWidth = ceil(self.label.sizeThatFits(room.size).width)
        let x = floor((width - markSize.width - gap - labelWidth) / 2)
        self.mark.frame = CGRect(x: x, y: floor(room.midY - markSize.height / 2), width: markSize.width, height: markSize.height)
        self.label.frame = CGRect(x: x + markSize.width + gap, y: room.minY, width: labelWidth, height: room.height)
    }
}

/// The PingoGram badge that waits behind the camera cutout: on a screenshot there is no cutout, so it shows.
public final class PingoBadgeView: UIView {
    /// This phone has a cutout the badge fits behind; on others there is nothing to choose.
    private(set) static var hasPlace = false

    private let capsule = PingoBadgeCapsule()
    private var isDark: Bool

    /// Puts it on the app's window, above everything there.
    public init(window: UIWindow) {
        self.isDark = window.traitCollection.userInterfaceStyle == .dark
        super.init(frame: CGRect(x: 0, y: 0, width: window.bounds.width, height: 70))
        self.autoresizingMask = [.flexibleWidth, .flexibleBottomMargin]
        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.layer.zPosition = 10_000
        self.addSubview(self.capsule)
        self.badgeChanged()
        NotificationCenter.default.addObserver(self, selector: #selector(self.badgeChanged), name: PingoBadge.changed, object: nil)
        window.addSubview(self)
    }

    required init?(coder: NSCoder) { return nil }

    public func setDark(_ isDark: Bool) {
        self.isDark = isDark
        self.badgeChanged()
    }

    @objc private func badgeChanged() {
        self.capsule.update(PingoBadge.current, isDark: self.isDark)
        self.setNeedsLayout()
    }

    override public func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        self.setNeedsLayout()
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        guard let window = self.window else {
            return
        }
        // With Display Zoom the cutout is not where the numbers below say.
        let isZoomed = window.screen.nativeScale > window.screen.scale + 0.01
        self.arrange(size: window.bounds.size, top: window.safeAreaInsets.top, isPhone: window.traitCollection.userInterfaceIdiom == .phone && !isZoomed)
    }

    func arrange(size: CGSize, top: CGFloat, isPhone: Bool) {
        // Without a cutout, or with the phone on its side, there is nothing to hide behind.
        let hasIsland = top >= 58, hasNotch = top >= 43 && !hasIsland
        self.capsule.isHidden = !isPhone || size.width > min(size.height, 500) || !(hasIsland || hasNotch)
        if !self.capsule.isHidden {
            PingoBadgeView.hasPlace = true
        }
        // The island is 37 points high and starts 48 points above the end of the safe area.
        self.capsule.place(width: size.width, top: hasIsland ? top - 48 : 0, isIsland: hasIsland)
    }
}
