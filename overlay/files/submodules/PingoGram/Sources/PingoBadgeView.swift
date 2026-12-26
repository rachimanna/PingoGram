import UIKit

/// The PingoGram badge that waits behind the camera cutout: on a screenshot there is no cutout, so it shows.
public final class PingoBadgeView: UIView {
    private let capsule = UIView()
    private let mark = UIImageView(image: PingoAssets.image("pingo-mark@3x", "png")?.withRenderingMode(.alwaysTemplate))
    private let label = UILabel()

    /// Puts it on the app's window, above everything there.
    public init(window: UIWindow) {
        super.init(frame: CGRect(x: 0, y: 0, width: window.bounds.width, height: 70))
        self.autoresizingMask = [.flexibleWidth, .flexibleBottomMargin]
        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.layer.zPosition = 10_000
        self.capsule.layer.cornerCurve = .continuous
        self.mark.contentMode = .scaleAspectFit
        self.label.text = "PingoGram"
        self.addSubview(self.capsule)
        self.capsule.addSubview(self.mark)
        self.capsule.addSubview(self.label)
        self.setDark(window.traitCollection.userInterfaceStyle == .dark)
        window.addSubview(self)
    }

    required init?(coder: NSCoder) { return nil }

    public func setDark(_ isDark: Bool) {
        self.capsule.backgroundColor = isDark ? .white : .black
        self.mark.tintColor = isDark ? .black : .white
        self.label.textColor = isDark ? .black : .white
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
        let height: CGFloat = hasIsland ? 35 : 25, width: CGFloat = hasIsland ? 122 : 98
        // The island is 37 points high and starts 48 points above the end of the safe area.
        let y: CGFloat = hasIsland ? top - 48 + 1 : 1
        self.capsule.frame = CGRect(x: (size.width - width) / 2, y: y, width: width, height: height)
        self.capsule.layer.cornerRadius = height / 2
        self.label.font = .systemFont(ofSize: hasIsland ? 14 : 11.5, weight: .bold)
        let markHeight = height * 0.69, markWidth = markHeight * 0.83
        let labelWidth = ceil(self.label.sizeThatFits(CGSize(width: width, height: height)).width), gap: CGFloat = hasIsland ? 6 : 4
        let x = floor((width - markWidth - gap - labelWidth) / 2)
        self.mark.frame = CGRect(x: x, y: (height - markHeight) / 2, width: markWidth, height: markHeight)
        self.label.frame = CGRect(x: x + markWidth + gap, y: 0, width: labelWidth, height: height)
    }
}
