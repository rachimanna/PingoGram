import Foundation
#if canImport(sqlcipher)
import sqlcipher
#else
import SQLite3
#endif

/// The login of one account: whoever has it is inside the account.
public struct PingoSession: Equatable, Codable, Sendable {
    public var datacenter: Int32
    public var user: Int64
    /// Login keys by data centre; the one of `datacenter` is always here.
    public var keys: [Int32: Data]
    public var isBot = false
    public var name = ""
    public var username: String?
    public var phone: String?

    public init(datacenter: Int32, user: Int64, keys: [Int32: Data]) {
        self.datacenter = datacenter
        self.user = user
        self.keys = keys
    }

    /// The number the server knows a key by.
    public static func keyId(_ key: Data) -> Int64 {
        return PingoTData.sha1(key).suffix(8).reversed().reduce(0) { $0 << 8 | Int64($1) }
    }

    var isWhole: Bool {
        return (1 ... 5).contains(self.datacenter) && self.user > 0 && self.keys[self.datacenter]?.count == 256
    }
}

public enum PingoSessionFiles {
    public enum Failure: Error {
        /// Nothing in the files looks like a session.
        case notFound
        /// The `tdata` folder has a passcode, or the given one is wrong.
        case locked
        /// A session without the account's number, which has to come in a `.json` next to it.
        case needsDetails
    }

    /// One file of what was picked; it is read only when needed.
    private struct File {
        let path: String
        let read: () -> Data?
        var name: String { return (self.path as NSString).lastPathComponent }
        var folder: String { return (self.path as NSString).deletingLastPathComponent }
    }

    // MARK: Reading

    /// Finds accounts in the picked files, folders and archives. Slow with a passcode: not for the main thread.
    public static func read(_ urls: [URL], passcode: String = "") throws -> [PingoSession] {
        var files: [File] = []
        for url in urls {
            let isOpened = url.startAccessingSecurityScopedResource()
            defer {
                if isOpened { url.stopAccessingSecurityScopedResource() }
            }
            // Read at once: the permission to read ends with this turn.
            for file in self.list(url) {
                if let data = file.read() {
                    files += self.unpack(file.path, data)
                }
            }
        }
        var found: [PingoSession] = []
        var failure = Failure.notFound
        for key in files where key.name == "key_datas" || key.name == "key_data0" || key.name == "key_data1" {
            let inside = Dictionary(files.filter { $0.folder == key.folder }.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
            do {
                found += try PingoTData.accounts(passcode: passcode, file: { inside[$0]?.read() })
            } catch PingoTData.Failure.locked {
                failure = .locked
            } catch {}
        }
        for file in files where file.name.hasSuffix(".session") {
            guard let data = file.read(), var session = self.database(data) else {
                continue
            }
            let twin = (file.path as NSString).deletingPathExtension + ".json"
            let json = files.first { $0.path == twin } ?? (files.filter { $0.name.hasSuffix(".session") }.count == 1 ? files.first { $0.name.hasSuffix(".json") } : nil)
            if let data = json?.read(), let details = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                self.add(details, to: &session)
            }
            if session.isWhole {
                found.append(session)
            } else if session.user == 0, failure == .notFound {
                failure = .needsDetails
            }
        }
        var seen = Set<Int64>()
        found = found.filter { $0.isWhole && seen.insert($0.user).inserted }
        if found.isEmpty {
            throw failure
        }
        return found
    }

    private static func isWanted(_ name: String) -> Bool {
        if name.hasSuffix(".session") || name.hasSuffix(".json") || name.hasSuffix(".zip") || name.hasPrefix("key_data") {
            return true
        }
        // The desktop app's own files: sixteen signs and the number of the copy.
        return name.count == 17 && name.dropLast().allSatisfy { $0.isHexDigit } && "s01".contains(name.last!)
    }

    private static func list(_ url: URL) -> [File] {
        let manager = FileManager.default
        var isFolder: ObjCBool = false
        guard manager.fileExists(atPath: url.path, isDirectory: &isFolder) else {
            return []
        }
        func file(_ url: URL, _ path: String) -> File? {
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= PingoZip.maxTotal else {
                return nil
            }
            return File(path: path, read: { try? Data(contentsOf: url) })
        }
        guard isFolder.boolValue else {
            return [file(url, url.lastPathComponent)].compactMap { $0 }
        }
        var result: [File] = []
        let all = manager.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])
        while let next = all?.nextObject() as? URL, result.count < 2000 {
            // The keys lie at the top; deeper there is only the cache.
            if all!.level > 3 {
                all?.skipDescendants()
            } else if self.isWanted(next.lastPathComponent), (try? next.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true, let found = file(next, next.pathComponents.suffix(all!.level + 1).joined(separator: "/")) {
                result.append(found)
            }
        }
        return result
    }

    private static func unpack(_ path: String, _ data: Data) -> [File] {
        guard PingoZip.isArchive(data), let entries = PingoZip.entries(data) else {
            return [File(path: path, read: { data })]
        }
        var left = PingoZip.maxTotal
        return entries.compactMap { entry in
            let file = File(path: path + "/" + entry.path, read: { PingoZip.read(entry, from: data) })
            guard self.isWanted(file.name), !entry.path.hasPrefix("__MACOSX") else {
                return nil
            }
            guard let content = file.read(), content.count <= left else {
                return nil
            }
            left -= content.count
            return File(path: file.path, read: { content })
        }
    }

    private static func add(_ details: [String: Any], to session: inout PingoSession) {
        func number(_ names: [String]) -> Int64 {
            for name in names {
                if let value = (details[name] as? NSNumber)?.int64Value ?? (details[name] as? String).flatMap(Int64.init), value > 0 {
                    return value
                }
            }
            return 0
        }
        func text(_ names: [String]) -> String? {
            return names.lazy.compactMap { details[$0] as? String }.first { !$0.isEmpty }
        }
        if session.user == 0 {
            session.user = number(["user_id", "id", "uid"])
        }
        session.isBot = session.isBot || details["is_bot"] as? Bool == true
        session.name = [text(["first_name"]), text(["last_name"])].compactMap { $0 }.joined(separator: " ")
        session.username = text(["username"])
        session.phone = text(["phone"])
    }

    // MARK: The .session database

    /// SQLite works with files, so the database lies on the disk for a moment and is then removed.
    private static func withFile<T>(_ body: (String) -> T) -> T {
        let path = NSTemporaryDirectory() + "pingo-\(UUID().uuidString).session"
        defer {
            for end in ["", "-journal", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + end) }
        }
        FileManager.default.createFile(atPath: path, contents: nil, attributes: [.protectionKey: FileProtectionType.complete])
        return body(path)
    }

    /// Telethon's and Pyrogram's sessions. Telethon's has no account number in most cases: `user` is then 0.
    private static func database(_ data: Data) -> PingoSession? {
        return self.withFile { path -> PingoSession? in
            guard let handle = FileHandle(forWritingAtPath: path) else {
                return nil
            }
            handle.write(data)
            handle.closeFile()
            var opened: OpaquePointer?
            defer { sqlite3_close(opened) }
            guard sqlite3_open_v2(path, &opened, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
                return nil
            }
            func first(_ query: String) -> [String: Any]? {
                var statement: OpaquePointer?
                defer { sqlite3_finalize(statement) }
                guard sqlite3_prepare_v2(opened, query, -1, &statement, nil) == SQLITE_OK, sqlite3_step(statement) == SQLITE_ROW else {
                    return nil
                }
                var row: [String: Any] = [:]
                for i in 0 ..< sqlite3_column_count(statement) {
                    guard let name = sqlite3_column_name(statement, i).map({ String(cString: $0) }) else {
                        continue
                    }
                    if sqlite3_column_type(statement, i) == SQLITE_BLOB, let bytes = sqlite3_column_blob(statement, i) {
                        row[name] = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, i)))
                    } else {
                        row[name] = sqlite3_column_int64(statement, i)
                    }
                }
                return row
            }
            guard let row = first("SELECT * FROM sessions WHERE length(auth_key) = 256 LIMIT 1"), let key = row["auth_key"] as? Data,
                  let datacenter = (row["dc_id"] as? Int64).flatMap(Int32.init(exactly:)), row["test_mode"] as? Int64 ?? 0 == 0 else {
                return nil
            }
            // Telethon keeps the account's own number under the made-up number 0.
            let user = row["user_id"] as? Int64 ?? first("SELECT hash FROM entities WHERE id = 0")?["hash"] as? Int64 ?? 0
            var session = PingoSession(datacenter: datacenter, user: max(0, user), keys: [datacenter: key])
            session.isBot = row["is_bot"] as? Int64 ?? 0 != 0
            return session
        }
    }

    /// Where each data centre is reached; Telethon wants it in the file.
    private static let addresses: [Int32: String] = [1: "149.154.175.53", 2: "149.154.167.51", 3: "149.154.175.100", 4: "149.154.167.91", 5: "91.108.56.130"]

    private static func telethon(_ session: PingoSession) -> Data? {
        guard let key = session.keys[session.datacenter], let address = self.addresses[session.datacenter] else {
            return nil
        }
        let hex = key.map { String(format: "%02x", $0) }.joined()
        let script = """
        CREATE TABLE version (version integer primary key);
        CREATE TABLE sessions (dc_id integer primary key, server_address text, port integer, auth_key blob, takeout_id integer);
        CREATE TABLE entities (id integer primary key, hash integer not null, username text, phone integer, name text, date integer);
        CREATE TABLE sent_files (md5_digest blob, file_size integer, type integer, id integer, hash integer, primary key(md5_digest, file_size, type));
        CREATE TABLE update_state (id integer primary key, pts integer, qts integer, date integer, seq integer);
        INSERT INTO version VALUES (7);
        INSERT INTO sessions VALUES (\(session.datacenter), '\(address)', 443, x'\(hex)', NULL);
        INSERT INTO entities VALUES (0, \(session.user), NULL, NULL, NULL, NULL);
        """
        return self.withFile { path -> Data? in
            var opened: OpaquePointer?
            let isDone = sqlite3_open_v2(path, &opened, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK && sqlite3_exec(opened, script, nil, nil, nil) == SQLITE_OK
            sqlite3_close(opened)
            return isDone ? FileManager.default.contents(atPath: path) : nil
        }
    }

    // MARK: Writing

    /// A ZIP with a `.session` and a `.json` for every account.
    public static func archive(_ sessions: [PingoSession]) -> Data? {
        var files: [(String, Data)] = []
        for session in sessions where session.isWhole {
            guard let database = self.telethon(session) else {
                return nil
            }
            var details: [String: Any] = ["session_file": "\(session.user)", "user_id": session.user, "dc_id": session.datacenter, "is_bot": session.isBot, "first_name": session.name]
            details["username"] = session.username
            details["phone"] = session.phone
            guard let json = try? JSONSerialization.data(withJSONObject: details, options: [.prettyPrinted, .sortedKeys]) else {
                return nil
            }
            files.append(("\(session.user).session", database))
            files.append(("\(session.user).json", json))
        }
        return files.isEmpty ? nil : PingoZip.archive(files.map { (name: $0.0, data: $0.1) })
    }
}
