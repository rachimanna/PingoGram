import UIKit

/// Choosing a photo that walks in Pingo's place.
public final class PingoSkinPage: PingoPage {
    /// Opens the photo library. The answer is nil when nothing was chosen.
    public var choose: ((@escaping (Result<Data, Error>?) -> Void) -> Void)?

    private static let zoom: CGFloat = 3
    private let pet = PingoChatPet(isAlwaysThere: true, staysInPlace: true)
    private let stage = UIView()
    private let main = UIButton(type: .custom)
    private let mainPanel = PingoPanelView()
    private let reset = PingoPanelView()
    private let resetButton = UIButton(type: .system)
    private let note = PingoPlateLabel(heading: false)
    private var isBusy = false
    private var problem: String?

    public init(isDark: Bool) {
        super.init(title: "Скин Пинго", isDark: isDark)
        self.stage.addSubview(self.pet)
        self.stage.isUserInteractionEnabled = false
        self.scroll.addSubview(self.stage)
        self.addPanel(self.mainPanel)
        self.addPanel(self.reset)
        self.main.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        self.main.setTitleColor(.white, for: .normal)
        self.main.setTitleColor(UIColor(white: 1, alpha: 0.6), for: .highlighted)
        self.main.addTarget(self, action: #selector(self.choosePressed), for: .touchUpInside)
        self.mainPanel.addSubview(self.main)
        self.resetButton.setTitle("Вернуть обычного Пинго", for: .normal)
        self.resetButton.titleLabel?.font = .systemFont(ofSize: 17)
        self.resetButton.addTarget(self, action: #selector(self.resetPressed), for: .touchUpInside)
        self.reset.addSubview(self.resetButton)
        self.scroll.addSubview(self.note)
        NotificationCenter.default.addObserver(self, selector: #selector(self.skinChanged), name: PingoChatPet.changed, object: nil)
        self.reload(animated: false)
    }

    required init?(coder: NSCoder) { return nil }

    override func reload(animated: Bool) {
        let isOn = PingoSkin.isOn
        self.main.setTitle(self.isBusy ? "Вырезаю фигуру…" : isOn ? "Поменять фото" : "Выбрать фото", for: .normal)
        self.main.isEnabled = !self.isBusy
        // The same blue in both looks: white letters on it are easy to read.
        self.mainPanel.backgroundColor = UIColor(red: 0, green: 0.408, blue: 0.812, alpha: 1)
        self.resetButton.setTitleColor(self.style.accent, for: .normal)
        self.reset.isHidden = !isOn || self.isBusy
        self.note.text = self.problem ?? "Лучше всего фото в полный рост: фигура вырежется и будет ходить сама. Если видно только лицо, оно будет прыгать. Фото остаётся на этом iPhone, скин видите только вы."
        self.note.apply(style: self.style)
        self.relayout()
    }

    override func layoutContent(x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        let size = PingoChatPet.size, zoom = PingoSkinPage.zoom
        var y = y + 16
        self.stage.bounds = CGRect(origin: .zero, size: size)
        self.stage.center = CGPoint(x: x + width / 2, y: y + size.height * zoom / 2)
        self.stage.transform = CGAffineTransform(scaleX: zoom, y: zoom)
        self.pet.frame = self.stage.bounds
        self.pet.update(width: size.width, isBusy: false)
        y += size.height * zoom + 20
        self.mainPanel.frame = CGRect(x: x, y: y, width: width, height: 56)
        self.main.frame = self.mainPanel.bounds
        y += 56
        if !self.reset.isHidden {
            self.reset.frame = CGRect(x: x, y: y + 10, width: width, height: 56)
            self.resetButton.frame = self.reset.bounds
            y += 66
        }
        return self.note.place(x: x, y: y + 14, width: width)
    }

    @objc private func skinChanged() {
        self.reload(animated: false)
    }

    @objc private func choosePressed() {
        self.problem = nil
        self.choose? { [weak self] result in
            guard let self, let result else {
                return
            }
            guard case let .success(photo) = result else {
                self.tell("Фото не открылось. Если оно в iCloud, проверьте интернет и попробуйте ещё раз.")
                return
            }
            self.isBusy = true
            self.reload(animated: false)
            PingoSkin.put(on: photo) { [weak self] failure in
                MainActor.assumeIsolated {
                    guard let self else {
                        return
                    }
                    self.isBusy = false
                    switch failure {
                    case .unreadable:
                        self.tell("Этот файл не открывается как фото. Выберите другое.")
                    case .notSaved:
                        self.tell("Не хватило места, чтобы сохранить скин. Освободите немного памяти и попробуйте ещё раз.")
                    case nil:
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        self.reload(animated: false)
                    }
                }
            }
        }
    }

    private func tell(_ problem: String) {
        self.problem = problem
        self.reload(animated: false)
        UIAccessibility.post(notification: .announcement, argument: problem)
    }

    @objc private func resetPressed() {
        UISelectionFeedbackGenerator().selectionChanged()
        self.problem = nil
        PingoSkin.takeOff()
    }
}
