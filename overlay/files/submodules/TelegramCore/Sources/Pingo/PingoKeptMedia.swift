import Foundation
import Postbox
import SwiftSignalKit

/// Photos and videos of deleted messages. The server no longer has them, so clearing the cache must not take them.
/// Each file gets a second name in a folder of its own: that takes no space, and the file lives while either name does.
/// `MediaBox` leaves a file with such a second name alone unless it is told to remove it for good.
public enum PingoKeptMedia {
    /// For one account. Above it the files kept first become ordinary cache again.
    public static let most: Int64 = 2 << 30
    /// A bigger file is not loaded by itself after its message was deleted.
    private static let mostToLoad: Int64 = 30 << 20

    /// Everything here runs on it, one after another: a message can be kept and removed again right away.
    private static let queue = DispatchQueue(label: "app.pingogram.kept-media", qos: .utility)
    /// How much each folder holds, counted once and then kept up to date. Used on the queue only.
    private nonisolated(unsafe) static var sizes: [String: Int64] = [:]

    /// Files that are kept as soon as they finish loading. Used on the queue only.
    private nonisolated(unsafe) static var waiting: [String: DisposableSet] = [:]
    private nonisolated(unsafe) static var tickets: [String: UUID] = [:]
    private struct Download {
        let path: String
        let box: MediaBox
        let id: MediaResourceId
        let begin: () -> Disposable
    }
    private nonisolated(unsafe) static var pending: [Download] = []

    private static func drain() {
        while self.waiting.count < 20, !self.pending.isEmpty {
            let item = self.pending.removeFirst()
            if self.waiting[item.path] != nil { continue }
            if FileManager.default.fileExists(atPath: item.box.storePathsForId(item.id).complete) {
                self.link(item.id, mediaBox: item.box)
            } else {
                self.wait(item.id, mediaBox: item.box, loading: item.begin())
            }
        }
    }

    private static func cancel(_ matches: (String) -> Bool) {
        self.pending.removeAll { matches($0.path) }
        for path in self.waiting.keys.filter(matches) {
            self.tickets[path] = nil
            self.waiting.removeValue(forKey: path)?.dispose()
        }
        self.drain()
    }

    /// False when it did not work out, and then the app's log says why.
    @discardableResult
    private static func attempt(_ what: String, _ work: () throws -> Void) -> Bool {
        do {
            try work()
            return true
        } catch {
            Logger.shared.log("PingoGram", "kept media: could not \(what): \(error)")
            return false
        }
    }

    private static func names(_ mediaBox: MediaBox) -> [String] {
        return (try? FileManager.default.contentsOfDirectory(atPath: mediaBox.pingoKeptFolder)) ?? []
    }

    private static func info(_ path: String) -> (size: Int64, kept: Date)? {
        guard let info = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.fileSizeKey, .addedToDirectoryDateKey]), let size = info.fileSize else {
            return nil
        }
        return (Int64(size), info.addedToDirectoryDate ?? .distantPast)
    }

    private static func counted(_ mediaBox: MediaBox) -> Int64 {
        if let size = self.sizes[mediaBox.pingoKeptFolder] {
            return size
        }
        let size = self.names(mediaBox).reduce(Int64(0)) { $0 + (self.info(mediaBox.pingoKeptPath(MediaResourceId($1)))?.size ?? 0) }
        self.sizes[mediaBox.pingoKeptFolder] = size
        return size
    }

    private static func link(_ id: MediaResourceId, mediaBox: MediaBox) {
        let size = self.counted(mediaBox), path = mediaBox.pingoKeptPath(id)
        // Not loaded, or kept already: nothing to do.
        let source = mediaBox.storePathsForId(id).complete
        guard FileManager.default.fileExists(atPath: source), !FileManager.default.fileExists(atPath: path) else {
            return
        }
        guard self.attempt("keep a file", { try FileManager.default.linkItem(atPath: source, toPath: path) }) else {
            return
        }
        self.sizes[mediaBox.pingoKeptFolder] = size + (self.info(path)?.size ?? 0)
        self.trim(mediaBox)
    }

    private static func wait(_ id: MediaResourceId, mediaBox: MediaBox, loading: Disposable? = nil) {
        let path = mediaBox.pingoKeptPath(id)
        guard self.waiting[path] == nil else {
            loading?.dispose()
            return
        }
        let wait = DisposableSet()
        self.waiting[path] = wait
        if let loading {
            wait.add(loading)
        }
        let ticket = UUID()
        self.tickets[path] = ticket
        wait.add((mediaBox.resourceData(id: id)
        |> filter { $0.complete }
        |> take(1)
        |> timeout(600.0, queue: Queue.concurrentDefaultQueue(), alternate: .complete())).startStrict(next: { _ in
            self.queue.async {
                if self.tickets[path] == ticket {
                    self.link(id, mediaBox: mediaBox)
                }
            }
        }, completed: {
            self.queue.async {
                if self.tickets[path] == ticket {
                    self.tickets[path] = nil
                    self.waiting.removeValue(forKey: path)?.dispose()
                    self.drain()
                }
            }
        }))
    }

    private static func unlink(_ id: MediaResourceId, mediaBox: MediaBox) {
        let size = self.counted(mediaBox), path = mediaBox.pingoKeptPath(id)
        if let file = self.info(path), self.attempt("let a file go", { try FileManager.default.removeItem(atPath: path) }) {
            self.sizes[mediaBox.pingoKeptFolder] = max(0, size - file.size)
        }
    }

    private static func trim(_ mediaBox: MediaBox) {
        guard self.counted(mediaBox) > self.most else {
            return
        }
        let files = self.names(mediaBox).map { MediaResourceId($0) }.map { ($0, self.info(mediaBox.pingoKeptPath($0))?.kept ?? .distantPast) }
        for (id, _) in files.sorted(by: { $0.1 < $1.1 }) {
            // A little more than needed, so this does not run for every next file.
            guard self.counted(mediaBox) > self.most / 10 * 9 else {
                return
            }
            self.unlink(id, mediaBox: mediaBox)
        }
    }

    /// `waits` is for media that is on the screen while it still loads.
    static func keep(_ message: Message, mediaBox: MediaBox, waits: Bool = false) {
        var ids: [MediaResourceId] = []
        addMessageMediaResourceIdsToRemove(message: message, resourceIds: &ids)
        guard !ids.isEmpty else {
            return
        }
        self.queue.async {
            self.attempt("make the folder") { try FileManager.default.createDirectory(atPath: mediaBox.pingoKeptFolder, withIntermediateDirectories: true) }
            for id in ids {
                if waits && !FileManager.default.fileExists(atPath: mediaBox.storePathsForId(id).complete) {
                    self.wait(id, mediaBox: mediaBox)
                } else {
                    self.link(id, mediaBox: mediaBox)
                }
            }
        }
    }

    /// A message that was deleted before the user saw it has no photo or video on the phone yet. The server still gives
    /// the file for a while after the message itself is gone, so it is loaded right away.
    @discardableResult
    static func load(_ message: Message, mediaBox: MediaBox) -> Bool {
        var files: [(id: MediaResourceId, reference: MediaResourceReference, type: MediaResourceUserContentType)] = []
        for media in message.effectiveMedia {
            let reference = AnyMediaReference.message(message: MessageReference(message), media: media)
            if let image = media as? TelegramMediaImage, let largest = largestImageRepresentation(image.representations) {
                files.append((largest.resource.id, reference.resourceReference(largest.resource), .image))
            } else if let file = media as? TelegramMediaFile, let size = file.size, size <= self.mostToLoad {
                files.append((file.resource.id, reference.resourceReference(file.resource), MediaResourceUserContentType(file: file)))
            }
        }
        guard !files.isEmpty else {
            return false
        }
        let batch = files
        let peer = message.id.peerId
        self.queue.async {
            for file in batch {
                let path = mediaBox.pingoKeptPath(file.id)
                guard self.waiting[path] == nil, !self.pending.contains(where: { $0.path == path }) else { continue }
                guard self.pending.count < 200 else { break }
                self.pending.append(Download(path: path, box: mediaBox, id: file.id, begin: {
                    fetchedMediaResource(mediaBox: mediaBox, userLocation: .peer(peer), userContentType: file.type, reference: file.reference).startStrict()
                }))
            }
            self.drain()
        }
        return true
    }

    /// The messages are being removed for good: their files become ordinary cache again.
    static func release(_ ids: [MessageId], transaction: Transaction, mediaBox: MediaBox) {
        guard self.hasFiles(mediaBox) else {
            return
        }
        var resourceIds: [MediaResourceId] = []
        for id in ids {
            if let message = transaction.getMessage(id) {
                addMessageMediaResourceIdsToRemove(message: message, resourceIds: &resourceIds)
            }
        }
        self.release(resourceIds, mediaBox: mediaBox)
    }

    static func hasFiles(_ mediaBox: MediaBox) -> Bool {
        return FileManager.default.fileExists(atPath: mediaBox.pingoKeptFolder)
    }

    static func release(media: [Media], mediaBox: MediaBox) {
        var resourceIds: [MediaResourceId] = []
        for item in media {
            addMessageMediaResourceIdsToRemove(media: item, resourceIds: &resourceIds)
        }
        self.release(resourceIds, mediaBox: mediaBox)
    }

    private static func release(_ resourceIds: [MediaResourceId], mediaBox: MediaBox) {
        guard !resourceIds.isEmpty else {
            return
        }
        self.queue.async {
            let paths = Set(resourceIds.map { mediaBox.pingoKeptPath($0) })
            self.cancel { paths.contains($0) }
            for id in resourceIds {
                self.unlink(id, mediaBox: mediaBox)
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
                    self.attempt("put a file back") { try FileManager.default.linkItem(atPath: mediaBox.pingoKeptPath(id), toPath: path) }
                }
            }
            self.trim(mediaBox)
        }
    }

    /// How much space they take. The first answer reads the disk: not for the main thread.
    public static func size(_ account: Account) -> Int64 {
        return self.queue.sync { self.counted(account.postbox.mediaBox) }
    }

    /// Removes the photos and videos of one account; the messages stay. False when something is left. Not for the main
    /// thread.
    public static func clear(_ account: Account) -> Bool {
        let mediaBox = account.postbox.mediaBox
        return self.queue.sync {
            self.cancel { $0.hasPrefix(mediaBox.pingoKeptFolder + "/") }
            let ids = self.names(mediaBox).map { MediaResourceId($0) }
            self.sizes[mediaBox.pingoKeptFolder] = nil
            guard self.hasFiles(mediaBox) else {
                return true
            }
            guard self.attempt("clear the folder", { try FileManager.default.removeItem(atPath: mediaBox.pingoKeptFolder) }) else {
                return false
            }
            guard !ids.isEmpty else {
                return true
            }
            // Nothing new is kept until the old files are gone, or it could go with them.
            let done = DispatchSemaphore(value: 0)
            let removal = mediaBox.removeCachedResources(ids, force: true).start(completed: { done.signal() })
            let result = done.wait(timeout: .now() + 60)
            removal.dispose()
            return result == .success
        }
    }
}
