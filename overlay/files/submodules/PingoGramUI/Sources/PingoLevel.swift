import Foundation
import UIKit
import Svg
import TelegramCore
import PingoGram

/// Posted on the main thread when the user chose another level or mark for their profile.
public let pingoOwnProfileChanged = Notification.Name("PingoOwnProfileChanged")

/// Stands for the chosen mark where Telegram keeps the number of a verifier's emoji.
public let pingoSealFileId: Int64 = -1

/// The chosen mark's line under the user's own profile, for this phone only; nil when there is no mark or it has no line.
public func pingoChosenVerification(peerId: EnginePeer.Id) -> PeerVerification? {
    return PingoSeal.shown?.note.map { PeerVerification(botId: peerId, iconFileId: pingoSealFileId, description: $0, descriptionEntities: []) }
}

/// The level the user chose for their own profile, or nil when it shows the real one. Only this phone shows it. The
/// points are made up to suit it, for the sheet that a tap on the level opens.
public func pingoChosenRating() -> TelegramStarRating? {
    guard let level = PingoCore.shared?.level, level > 0 else {
        return nil
    }
    let start = Int64(level * level) * 100
    let next = Int64((level + 1) * (level + 1)) * 100
    return TelegramStarRating(level: Int32(level), currentLevelStars: start, stars: (start + next) / 2, nextLevelStars: next)
}

/// Telegram's own badge for a level, without the number.
func pingoLevelShape(_ level: Int) -> UIImage? {
    let index = level <= 10 ? max(1, level) : min(90, level / 10 * 10)
    guard let url = Bundle.main.url(forResource: "profile_level\(index)_inner", withExtension: "svg"), let data = try? Data(contentsOf: url) else {
        return nil
    }
    return drawSvgImage(data: data, size: CGSize(width: 112.0, height: 112.0), backgroundColor: nil, foregroundColor: nil, scale: 0.0, opaque: false)?.withRenderingMode(.alwaysTemplate)
}
