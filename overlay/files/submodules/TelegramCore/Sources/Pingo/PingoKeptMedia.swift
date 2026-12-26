import Foundation
import Postbox

/// Photos and videos of deleted messages. The server no longer has them, so clearing the cache must not take them.
/// Each file gets a second name in a folder of its own: that takes no space, and the file lives while either name does.
/// `MediaBox` leaves a file with such a second name alone unless it is told to remove it for good.
public enum PingoKeptMedia {
    /// One after another: a message can be kept and removed again right away.
    private static let queue = DispatchQueue(label: "app.pingogram.kept-media", qos: .utility)

    private static func names(_ mediaBox: MediaBox) -> [String] {
        return (try? FileManager.default.contentsOfDirectory(atPath: mediaBox.pingoKeptFolder)) ?? []
    }

    static func keep(_ message: Message, mediaBox: MediaBox) {
        var ids: [MediaResourceId] = []
        addMessageMediaResourceIdsToRemove(message: message, resourceIds: &ids)
        guard !ids.isEmpty else {
            return
        }
        self.queue.async {
            try? FileManager.default.createDirectory(atPath: mediaBox.pingoKeptFolder, withIntermediateDirectories: true)
            for id in ids {
                try? FileManager.default.linkItem(atPath: mediaBox.storePathsForId(id).complete, toPath: mediaBox.pingoKeptPath(id))
            }
        }
    }

    /// The messages are being removed for good: their files become ordinary cache again.
    static func release(_ ids: [MessageId], transaction: Transaction, mediaBox: MediaBox) {
        guard FileManager.default.fileExists(atPath: mediaBox.pingoKeptFolder) else {
            return
        }
        var resourceIds: [MediaResourceId] = []
        for id in ids {
            if let message = transaction.getMessage(id) {
                addMessageMediaResourceIdsToRemove(message: message, resourceIds: &resourceIds)
            }
        }
        guard !resourceIds.isEmpty else {
            return
        }
        self.queue.async {
            for id in resourceIds {
                unlink(mediaBox.pingoKeptPath(id))
            }
        }
    }

    /// Puts back what something else removed. Runs when an account opens.
    public static func restore(_ account: Account) {
        let mediaBox = account.postbox.mediaBox
        self.queue.async {
            for name in self.names(mediaBox) {
                let id = MediaResourceId(name)
                let path = mediaBox.storePathsForId(id).complete
                if !FileManager.default.fileExists(atPath: path) {
                    try? FileManager.default.linkItem(atPath: mediaBox.pingoKeptPath(id), toPath: path)
                }
            }
        }
    }

    /// How much space they take. Reads the disk: not for the main thread.
    public static func size(_ account: Account) -> Int64 {
        let mediaBox = account.postbox.mediaBox
        return self.names(mediaBox).reduce(0) { total, name in
            let size = (try? FileManager.default.attributesOfItem(atPath: mediaBox.pingoKeptPath(MediaResourceId(name))))?[.size] as? NSNumber
            return total + (size?.int64Value ?? 0)
        }
    }

    /// Removes the photos and videos; the messages stay. Not for the main thread.
    public static func clear(_ account: Account) {
        let mediaBox = account.postbox.mediaBox
        let ids = self.queue.sync { () -> [MediaResourceId] in
            let ids = self.names(mediaBox).map { MediaResourceId($0) }
            try? FileManager.default.removeItem(atPath: mediaBox.pingoKeptFolder)
            return ids
        }
        if !ids.isEmpty {
            let _ = mediaBox.removeCachedResources(ids, force: true).start()
        }
    }
}
