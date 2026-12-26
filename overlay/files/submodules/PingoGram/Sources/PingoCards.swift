import UIKit

/// The frosted look: the part of a ready-made blur of the background that lies behind the piece. No live blur, and
/// every layer rounds only itself, so the phone never has to draw the piece aside first.
class PingoGlassView: UIView {
    private let blur = CALayer()
    private let tintLayer = CALayer()
    private var picture = CGSize.zero
    let content = UIView()

    init(radius: CGFloat) {
        super.init(frame: .zero)
        for layer in [self.blur, self.tintLayer, self.content.layer] {
            layer.cornerRadius = radius
            layer.cornerCurve = .continuous
        }
        self.blur.masksToBounds = true
        self.tintLayer.masksToBounds = true
        self.tintLayer.borderWidth = 1 / UIScreen.main.scale
        self.layer.addSublayer(self.blur)
        self.layer.addSublayer(self.tintLayer)
        self.addSubview(self.content)
    }

    required init?(coder: NSCoder) { return nil }

    func apply(style: PingoStyle, blurred: UIImage?) {
        withoutAnimation {
            self.blur.contents = blurred?.cgImage
            self.picture = blurred?.size ?? .zero
            self.tintLayer.backgroundColor = style.tint.cgColor
            self.tintLayer.borderColor = style.edge.cgColor
        }
    }

    /// `backdrop` is the background's frame in this view's own coordinates.
    func place(backdrop: CGRect) {
        withoutAnimation {
            if self.blur.frame != self.bounds {
                self.blur.frame = self.bounds
                self.tintLayer.frame = self.bounds
                self.content.frame = self.bounds
            }
            // The picture fills the background and is cut evenly on two sides, like the sharp one.
            guard self.picture.width > 0, self.picture.height > 0 else {
                return
            }
            let scale = max(backdrop.width / self.picture.width, backdrop.height / self.picture.height)
            let width = self.picture.width * scale, height = self.picture.height * scale
            self.blur.contentsRect = CGRect(
                x: ((width - backdrop.width) / 2 - backdrop.minX) / width, y: ((height - backdrop.height) / 2 - backdrop.minY) / height,
                width: self.bounds.width / width, height: self.bounds.height / height
            )
        }
    }
}

final class PingoSwitch: UIView {
    private let knob = UIView()
    private(set) var isOn = false
    private var style: PingoStyle?

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 62, height: 30))
        self.layer.cornerRadius = 15
        self.knob.backgroundColor = .white
        self.knob.layer.cornerRadius = 12
        self.knob.frame = CGRect(x: 3, y: 3, width: 36, height: 24)
        self.addSubview(self.knob)
    }

    required init?(coder: NSCoder) { return nil }

    func update(isOn: Bool, style: PingoStyle, animated: Bool) {
        self.isOn = isOn
        self.style = style
        let change = {
            self.backgroundColor = isOn ? style.switchOn : style.switchOff
            self.knob.frame.origin.x = isOn ? 23 : 3
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: change)
        } else {
            change()
        }
    }
}

public struct PingoRow {
    public enum Trailing {
        case toggle(Bool)
        case link(String)
        case delete
        case none
    }

    let title: String
    var subtitle: String?
    var trailing: Trailing
    /// Tapping a row with a switch flips it, unless the row also opens a list.
    var opens = false
    var isEnabled = true

    public init(title: String, subtitle: String? = nil, trailing: Trailing, opens: Bool = false, isEnabled: Bool = true) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
        self.opens = opens
        self.isEnabled = isEnabled
    }
}

final class PingoRowView: UIControl {
    var onOpen: (() -> Void)?
    var onToggle: ((Bool) -> Void)?
    var onDelete: (() -> Void)?

    private let title = UILabel()
    private let subtitle = UILabel()
    private let value = UILabel()
    private let toggle = PingoSwitch()
    private let arrow = UIImageView()
    private let remove = UIButton(type: .system)
    private let line = UIView()
    private(set) var row = PingoRow(title: "", trailing: .none)

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.title.font = .systemFont(ofSize: 17)
        self.title.numberOfLines = 0
        self.subtitle.font = .systemFont(ofSize: 13)
        self.subtitle.numberOfLines = 0
        self.value.font = .systemFont(ofSize: 17)
        self.arrow.image = UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        self.arrow.contentMode = .center
        self.remove.setImage(UIImage(systemName: "minus.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20)), for: .normal)
        self.remove.tintColor = color(0xff5a52)
        self.remove.accessibilityLabel = "Удалить"
        self.remove.addTarget(self, action: #selector(self.deletePressed), for: .touchUpInside)
        for view in [self.line, self.title, self.subtitle, self.value, self.toggle, self.arrow] {
            view.isUserInteractionEnabled = false
            self.addSubview(view)
        }
        self.addSubview(self.remove)
        self.toggle.isUserInteractionEnabled = true
        self.toggle.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.togglePressed)))
        self.addTarget(self, action: #selector(self.rowPressed), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { return nil }

    override var isHighlighted: Bool {
        didSet {
            self.backgroundColor = self.isHighlighted ? UIColor(white: 1, alpha: 0.1) : nil
            // Only a pressed row can stick out of the card's round corners.
            self.superview?.layer.masksToBounds = self.isHighlighted
        }
    }

    func update(_ row: PingoRow, style: PingoStyle, isFirst: Bool, animated: Bool) {
        self.row = row
        self.isEnabled = row.isEnabled
        self.title.text = row.title
        self.title.textColor = style.text
        self.subtitle.text = row.subtitle
        self.subtitle.textColor = style.secondary
        self.value.textColor = style.secondary
        self.arrow.tintColor = style.secondary
        self.line.backgroundColor = style.line
        self.line.isHidden = isFirst
        self.toggle.isHidden = true
        self.arrow.isHidden = true
        self.value.isHidden = true
        self.remove.isHidden = true
        self.isAccessibilityElement = true
        self.accessibilityLabel = [row.title, row.subtitle].compactMap { $0 }.joined(separator: ", ")
        self.accessibilityTraits = row.isEnabled ? .button : [.button, .notEnabled]
        self.accessibilityValue = nil
        self.accessibilityCustomActions = nil
        switch row.trailing {
        case let .toggle(isOn):
            self.toggle.isHidden = false
            self.toggle.alpha = row.isEnabled ? 1 : 0.45
            self.toggle.update(isOn: isOn, style: style, animated: animated)
            self.accessibilityValue = isOn ? "Включено" : "Выключено"
            if row.opens {
                self.accessibilityCustomActions = [UIAccessibilityCustomAction(name: isOn ? "Выключить" : "Включить", target: self, selector: #selector(self.toggleAction))]
            }
        case let .link(text):
            self.value.isHidden = false
            self.arrow.isHidden = !row.isEnabled
            self.value.text = text
            self.accessibilityValue = text
        case .delete:
            self.remove.isHidden = false
            self.isAccessibilityElement = false
        case .none:
            break
        }
    }

    /// Lays out for `width` and returns the height it needs.
    func layout(width: CGFloat) -> CGFloat {
        let side: CGFloat = 18
        var right = width - side
        switch self.row.trailing {
        case .toggle: right -= 62 + 14
        case .link:
            let size = self.value.sizeThatFits(CGSize(width: width / 2, height: 40))
            right -= min(size.width, width / 2) + (self.row.isEnabled ? 20 : 0) + 14
        case .delete: right -= 30 + 8
        case .none: break
        }
        let fit = CGSize(width: right - side, height: .greatestFiniteMagnitude)
        let titleHeight = ceil(self.title.sizeThatFits(fit).height)
        let subtitleHeight = self.row.subtitle == nil ? 0 : ceil(self.subtitle.sizeThatFits(fit).height) + 2
        let height = max(56, titleHeight + subtitleHeight + 18)
        let top = floor((height - titleHeight - subtitleHeight) / 2)
        self.title.frame = CGRect(x: side, y: top, width: fit.width, height: titleHeight)
        self.subtitle.frame = CGRect(x: side, y: top + titleHeight + 2, width: fit.width, height: max(0, subtitleHeight - 2))
        self.toggle.center = CGPoint(x: width - side - 31, y: height / 2)
        self.arrow.frame = CGRect(x: width - side - 10, y: 0, width: 10, height: height)
        let valueRight = width - side - (self.row.isEnabled ? 20 : 0)
        self.value.frame = CGRect(x: right + 14, y: 0, width: valueRight - right - 14, height: height)
        self.remove.frame = CGRect(x: width - side - 34, y: (height - 44) / 2, width: 44, height: 44)
        self.line.frame = CGRect(x: 0, y: 0, width: width, height: 1)
        return height
    }

    @objc private func rowPressed() {
        if self.row.opens {
            self.onOpen?()
        } else if case .toggle = self.row.trailing {
            self.flip()
        }
    }

    @objc private func togglePressed() {
        if self.isEnabled {
            self.flip()
        } else {
            self.onOpen?()
        }
    }

    @objc private func toggleAction() -> Bool {
        self.flip()
        return true
    }

    private func flip() {
        UISelectionFeedbackGenerator().selectionChanged()
        self.onToggle?(!self.toggle.isOn)
    }

    @objc private func deletePressed() {
        self.onDelete?()
    }
}

final class PingoCardView: PingoGlassView {
    private var rows: [PingoRowView] = []

    init() {
        super.init(radius: 26)
    }

    required init?(coder: NSCoder) { return nil }

    func update(_ models: [PingoRow], style: PingoStyle, animated: Bool, bind: (Int, PingoRowView) -> Void) {
        while self.rows.count > models.count {
            self.rows.removeLast().removeFromSuperview()
        }
        while self.rows.count < models.count {
            let row = PingoRowView()
            self.rows.append(row)
            self.content.addSubview(row)
        }
        for (i, model) in models.enumerated() {
            self.rows[i].update(model, style: style, isFirst: i == 0, animated: animated)
            bind(i, self.rows[i])
        }
    }

    func layout(width: CGFloat) -> CGFloat {
        var y: CGFloat = 0
        for row in self.rows {
            let height = row.layout(width: width)
            row.frame = CGRect(x: 0, y: y, width: width, height: height)
            y += height
        }
        return y
    }
}
