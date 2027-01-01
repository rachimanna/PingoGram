import Foundation
import Postbox

/// Ghost mode: what the server is not told, so others do not see it. The app fills this in at launch, for the same
/// reason as `PingoDeletedMessages`. Chats and stories still count as read on this device: Telegram keeps a local mark
/// that is ahead of the server's (ServerReadStateWrite.swift).
public struct PingoGhost {
    public enum Trace {
        case online
        case read
        case typing
        case stories
        case screenshots
    }

    private static nonisolated(unsafe) var isHidden: ((Trace) -> Bool)?

    public static func install(_ isHidden: @escaping (Trace) -> Bool) {
        self.isHidden = isHidden
    }

    public static func hides(_ trace: Trace) -> Bool {
        return self.isHidden?(trace) == true
    }

    /// Typing, recording, sending a file and choosing a sticker, and the end of these. Speaking in a voice chat and
    /// shared emoji effects are not traces: others are meant to see them.
    static func hides(_ activity: PeerInputActivity?) -> Bool {
        switch activity {
        case .speakingInGroupCall, .interactingWithEmoji, .seeingEmojiInteraction:
            return false
        default:
            return self.hides(.typing)
        }
    }
}
