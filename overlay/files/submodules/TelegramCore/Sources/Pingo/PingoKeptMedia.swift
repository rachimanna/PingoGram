import Foundation
import Postbox

/// Photos and videos of deleted messages. The server no longer has them, so clearing the cache must not take them.
/// Each file gets a second name in a folder of its own: that takes no space, and the file lives while either name does.
public enum PingoKeptMedia {
    private static func folder(_ mediaBox: MediaBox) -> String {
        // `MediaBox.removeCachedResources` knows this name too.
        return mediaBox.basePath + "-pingo-deleted"
    }

    private static func names(_ mediaBox: MediaBox) -> [String] {
        return (try? FileManager.default.contentsOfDirectory(atPath: self.folder(mediaBox))) ?? []
    }

    static func keep(_ message: Message, mediaBox: MediaBox) {
        var ids: [MediaResourceId] = []
        addMessageMediaResourceIdsToRemove(message: message, resourceIds: &ids)
        guard !ids.isEmpty else {
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let folder = self.folder(mediaBox)
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            for id in ids {
                let path = mediaBox.storePathsForId(id).complete
                try? FileManager.default.linkItem(atPath: path, toPath: folder + "/" + (path as NSString).lastPathComponent)
            }
        }
    }

    /// Puts back what was cleared together with the rest of the cache.
    public static func restore(_ mediaBox: MediaBox) {
        DispatchQueue.global(qos: .utility).async {
            let folder = self.folder(mediaBox)
            for name in self.names(mediaBox) {
                let path = mediaBox.storePathsForId(MediaResourceId(name)).complete
                if !FileManager.default.fileExists(atPath: path) {
                    try? FileManager.default.linkItem(atPath: folder + "/" + name, toPath: path)
                }
            }
        }
    }

    /// How much space they take. Reads the disk: not for the main thread.
    public static func size(_ mediaBox: MediaBox) -> Int64 {
        let folder = self.folder(mediaBox)
        return self.names(mediaBox).reduce(0) { total, name in
            let size = (try? FileManager.default.attributesOfItem(atPath: folder + "/" + name))?[.size] as? NSNumber
            return total + (size?.int64Value ?? 0)
        }
    }

    /// Removes the photos and videos; the messages stay. Not for the main thread.
    public static func clear(_ mediaBox: MediaBox) {
        let ids = self.names(mediaBox).map { MediaResourceId($0) }
        try? FileManager.default.removeItem(atPath: self.folder(mediaBox))
        if !ids.isEmpty {
            let _ = mediaBox.removeCachedResources(ids, force: true).start()
        }
    }
}
