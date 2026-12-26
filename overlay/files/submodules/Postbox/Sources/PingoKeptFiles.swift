import Foundation

/// Where the files of deleted messages have their second names; see `PingoKeptMedia` in TelegramCore.
public extension MediaBox {
    static func pingoKeptFolder(basePath: String) -> String {
        return basePath + "-pingo-deleted"
    }

    var pingoKeptFolder: String {
        return MediaBox.pingoKeptFolder(basePath: self.basePath)
    }

    func pingoKeptPath(_ id: MediaResourceId) -> String {
        return self.pingoKeptFolder + "/" + id.stringRepresentation
    }

    internal func pingoIsKept(_ id: MediaResourceId) -> Bool {
        return access(self.pingoKeptPath(id), F_OK) == 0
    }
}
