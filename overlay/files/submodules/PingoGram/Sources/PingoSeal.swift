import UIKit

/// Whose verification mark the user's own profile shows on this phone. The numbers are kept in the settings file.
public enum PingoSeal: UInt32, CaseIterable {
    case major = 0
    case hold = 3
    case pingo = 1
    case check = 2

    /// Beside a name, as wide as the marks that Telegram draws there.
    static let nameSize: CGFloat = 18
    private nonisolated(unsafe) static var pictures: [String: UIImage] = [:]

    /// The mark to show now; nil while the user has it off.
    public static var shown: PingoSeal? {
        guard let core = PingoCore.shared, core.isOn(.verification) else {
            return nil
        }
        return PingoSeal(rawValue: core.seal) ?? .major
    }

    /// Everything the user changed in their own profile, to see whether a page has to be drawn again.
    public static var profileLook: String {
        return "\(PingoCore.shared?.level ?? 0) \(PingoSeal.shown?.title ?? "")"
    }

    var title: String {
        switch self {
        case .major: return "Major"
        case .hold: return "Hold"
        case .pingo: return "PingoGram"
        case .check: return "Галочка"
        }
    }

    /// The line under the profile. Telegram's own check mark has none.
    public var note: String? {
        return self == .check ? nil : "Этот аккаунт верифицирован организацией «\(self.title)»."
    }

    private var file: String {
        switch self {
        case .major: return "pingo-seal-crown@3x"
        case .hold: return "pingo-seal-hold@3x"
        case .pingo: return "pingo-seal-pingo@3x"
        case .check: return "pingo-seal-check@3x"
        }
    }

    /// A template, drawn once per size. Main thread only.
    public func image(size: CGFloat) -> UIImage? {
        let key = "\(self.rawValue) \(size)"
        if let picture = PingoSeal.pictures[key] {
            return picture
        }
        guard let file = PingoAssets.image(self.file, "png") else {
            return nil
        }
        let picture = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
            file.draw(in: CGRect(x: 0, y: 0, width: size, height: size))
        }.withRenderingMode(.alwaysTemplate)
        PingoSeal.pictures[key] = picture
        return picture
    }
}
