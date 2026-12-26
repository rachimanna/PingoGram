import Foundation

/// Every way a stored message gets replaced goes through here: a local timer, an edit from the server, a history page.
/// Postbox does not know the types of media, so TelegramCore fills this in; see `PingoRestrictions`.
public enum PingoStoreHook {
    /// Whether the new version is worth comparing with the stored one. Asked for every message: has to be quick.
    public nonisolated(unsafe) static var matters: ((StoreMessage) -> Bool)?
    /// The version to store, made from the stored one and the new one.
    public nonisolated(unsafe) static var merge: ((Message, StoreMessage, MediaBox) -> StoreMessage)?

    static func merged(_ stored: Message, _ new: StoreMessage, mediaBox: MediaBox?) -> StoreMessage {
        guard let mediaBox, let matters = self.matters, let merge = self.merge, matters(new) else {
            return new
        }
        return merge(stored, new, mediaBox)
    }
}
