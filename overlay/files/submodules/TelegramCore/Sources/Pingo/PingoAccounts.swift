import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi
import MtProtoKit

/// Marks a bot's account in its own store.
let pingoBotKey = "pingo:bot"

/// The server's answer to a bot that asks for something only people have.
private func pingoIsBotRefusal(_ error: MTRpcError) -> Bool {
    return error.errorDescription == "BOT_METHOD_INVALID"
}

/// A bot has no chat list and no history to ask for: `empty` stands in for them.
func pingoForBots<T>(_ empty: T) -> (Signal<T, MTRpcError>) -> Signal<T, MTRpcError> {
    return { signal in
        return signal
        |> `catch` { error -> Signal<T, MTRpcError> in
            return pingoIsBotRefusal(error) ? .single(empty) : .fail(error)
        }
    }
}

/// Asking again never helps a bot; without this the phone would ask every few seconds for as long as the app is open.
func pingoStopForBots<T>(_ signal: Signal<T, MTRpcError>) -> Signal<T, MTRpcError> {
    return signal
    |> `catch` { error -> Signal<T, MTRpcError> in
        return pingoIsBotRefusal(error) ? .never() : .fail(error)
    }
}

/// Opens accounts by their login keys, the way Telegram itself restores them. Returns the first new one, now the current
/// account; nil when there was nothing new. With `onlyWhenEmpty`, nothing happens if the app already has an account.
public func pingoAddAccounts(accountManager: AccountManager<TelegramAccountManagerTypes>, sessions: [AccountBackupData], onlyWhenEmpty: Bool) -> Signal<AccountRecordId?, NoError> {
    return accountManager.transaction { transaction -> AccountRecordId? in
        let records = transaction.getRecords()
        if onlyWhenEmpty && !records.isEmpty {
            return nil
        }
        var order: Int32 = 0
        var known = Set<Int64>()
        for record in records {
            var user: Int64?
            var isLoggedOut = false
            for attribute in record.attributes {
                switch attribute {
                case let .sortOrder(sortOrder):
                    order = max(order, sortOrder.order)
                case let .backupData(backup):
                    user = backup.data?.peerId
                case .loggedOut:
                    isLoggedOut = true
                default:
                    break
                }
            }
            if let user, !isLoggedOut {
                known.insert(user)
            }
        }
        var first: AccountRecordId?
        for session in sessions where known.insert(session.peerId).inserted {
            order += 1
            let id = transaction.createRecord([
                .environment(AccountEnvironmentAttribute(environment: .production)),
                .sortOrder(AccountSortOrderAttribute(order: order)),
                .backupData(AccountBackupDataAttribute(data: session))
            ])
            if first == nil {
                first = id
            }
        }
        if let first {
            transaction.setCurrentId(first)
            transaction.removeAuth()
        }
        return first
    }
}

/// The login keys of an open account.
public func pingoAccountKeys(account: Account) -> Signal<AccountBackupData?, NoError> {
    return accountBackupData(postbox: account.postbox)
}

/// Asks the server who the account belongs to: an account opened by its keys starts without its own name.
public func pingoLoadOwnPeer(account: Account) -> Signal<Never, NoError> {
    return account.postbox.transaction { transaction -> Bool in
        return transaction.getPeer(account.peerId) != nil
    }
    |> mapToSignal { isKnown -> Signal<Never, NoError> in
        if isKnown {
            return .complete()
        }
        return account.network.request(Api.functions.users.getUsers(id: [.inputUserSelf]))
        |> retryRequest
        |> mapToSignal { users -> Signal<Never, NoError> in
            return account.postbox.transaction { transaction -> Void in
                updatePeers(transaction: transaction, accountPeerId: account.peerId, peers: AccumulatedPeers(users: users))
            }
            |> ignoreValues
        }
    }
}

// MARK: Bots

public enum PingoBotError {
    case invalidToken
    case limitExceeded
    /// BotFather did not send the token.
    case noToken
    case generic
}

/// The bots the account made.
public func pingoOwnBots(account: Account) -> Signal<[EnginePeer], NoError> {
    return account.network.request(Api.functions.bots.getAdminedBots())
    |> `catch` { _ -> Signal<[Api.User], NoError> in
        return .single([])
    }
    |> mapToSignal { users -> Signal<[EnginePeer], NoError> in
        return account.postbox.transaction { transaction -> [EnginePeer] in
            updatePeers(transaction: transaction, accountPeerId: account.peerId, peers: AccumulatedPeers(users: users))
            return users.compactMap { transaction.getPeer($0.peerId).flatMap(EnginePeer.init) }
        }
    }
}

private func pingoNewMessages(account: Account, peer: Api.InputPeer, after: Int32) -> Signal<[(id: Int32, text: String)], PingoBotError> {
    return account.network.request(Api.functions.messages.getHistory(peer: peer, offsetId: 0, offsetDate: 0, addOffset: 0, limit: 10, maxId: 0, minId: after, hash: 0))
    |> mapError { _ -> PingoBotError in
        return .generic
    }
    |> map { result -> [(id: Int32, text: String)] in
        let messages: [Api.Message]
        switch result {
        case let .messages(data):
            messages = data.messages
        case let .messagesSlice(data):
            messages = data.messages
        case let .channelMessages(data):
            messages = data.messages
        case .messagesNotModified:
            messages = []
        }
        return messages.compactMap { message -> (id: Int32, text: String)? in
            guard case let .message(data) = message else {
                return nil
            }
            return (data.id, data.message)
        }
    }
}

/// Looks for a new message once a second until `find` finds what it wants in one.
private func pingoAwait(account: Account, peer: Api.InputPeer, after: Int32, tries: Int, find: @escaping (Int32, String) -> String?) -> Signal<String, PingoBotError> {
    return pingoNewMessages(account: account, peer: peer, after: after)
    |> delay(1.0, queue: Queue.concurrentDefaultQueue())
    |> mapToSignal { messages -> Signal<String, PingoBotError> in
        for message in messages {
            if let found = find(message.id, message.text) {
                return .single(found)
            }
        }
        if tries <= 1 {
            return .fail(.noToken)
        }
        return pingoAwait(account: account, peer: peer, after: after, tries: tries - 1, find: find)
    }
}

private func pingoSend(account: Account, peerId: PeerId, text: String) -> Signal<Void, PingoBotError> {
    return enqueueMessages(account: account, peerId: peerId, messages: [.message(text: text, attributes: [], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])])
    |> map { _ -> Void in }
    |> castError(PingoBotError.self)
}

/// The token of the user's own bot. Only BotFather gives it out, so the usual two messages are sent to him.
public func pingoBotToken(account: Account, botId: PeerId, username: String) -> Signal<String, PingoBotError> {
    // A token begins with its bot's number: another bot's token cannot be taken by mistake.
    let pattern = "\\b\(botId.id._internalGetInt64Value()):[A-Za-z0-9_-]{30,}"
    return _internal_resolvePeerByName(account: account, name: "BotFather", referrer: nil)
    |> mapToSignal { result -> Signal<PeerId?, NoError> in
        guard case let .result(peerId) = result else {
            return .complete()
        }
        return .single(peerId)
    }
    |> take(1)
    |> mapToSignal { peerId -> Signal<(PeerId, Api.InputPeer)?, NoError> in
        return account.postbox.transaction { transaction -> (PeerId, Api.InputPeer)? in
            guard let peerId, let peer = transaction.getPeer(peerId), let inputPeer = apiInputPeer(peer) else {
                return nil
            }
            return (peerId, inputPeer)
        }
    }
    |> castError(PingoBotError.self)
    |> mapToSignal { father -> Signal<String, PingoBotError> in
        guard let (peerId, peer) = father else {
            return .fail(.noToken)
        }
        return pingoNewMessages(account: account, peer: peer, after: 0)
        |> mapToSignal { messages -> Signal<String, PingoBotError> in
            let last = messages.map { $0.id }.max() ?? 0
            return pingoSend(account: account, peerId: peerId, text: "/token")
            |> mapToSignal { _ -> Signal<String, PingoBotError> in
                // His question about which bot.
                return pingoAwait(account: account, peer: peer, after: last, tries: 15, find: { id, text in
                    return text == "/token" ? nil : String(id)
                })
            }
            |> mapToSignal { question -> Signal<String, PingoBotError> in
                return pingoSend(account: account, peerId: peerId, text: "@" + username)
                |> mapToSignal { _ -> Signal<String, PingoBotError> in
                    return pingoAwait(account: account, peer: peer, after: Int32(question) ?? last, tries: 15, find: { _, text in
                        return text.range(of: pattern, options: .regularExpression).map { String(text[$0]) }
                    })
                }
            }
        }
    }
    // Without a connection the search for BotFather would wait for ever.
    |> timeout(60.0, queue: Queue.concurrentDefaultQueue(), alternate: .fail(.noToken))
}

private func pingoLogInBot(accountManager: AccountManager<TelegramAccountManagerTypes>, account: UnauthorizedAccount, token: String, mayMove: Bool) -> Signal<AccountBackupData, PingoBotError> {
    account.shouldBeServiceTaskMaster.set(.single(.always))
    return account.network.request(Api.functions.auth.importBotAuthorization(flags: 0, apiId: account.networkArguments.apiId, apiHash: account.networkArguments.apiHash, botAuthToken: token), automaticFloodWait: false)
    |> mapError { error -> (Int32?, PingoBotError) in
        let text: String = error.errorDescription ?? ""
        if let range = text.range(of: "_MIGRATE_"), let datacenterId = Int32(text[range.upperBound...]) {
            return (datacenterId, .generic)
        } else if text.hasPrefix("FLOOD_WAIT") {
            return (nil, .limitExceeded)
        } else if text.hasPrefix("ACCESS_TOKEN") {
            return (nil, .invalidToken)
        } else {
            return (nil, .generic)
        }
    }
    |> map { authorization -> AccountBackupData? in
        guard case let .authorization(data) = authorization else {
            return nil
        }
        let datacenterId = account.masterDatacenterId
        guard let info = account.network.context.authInfoForDatacenter(withId: Int(datacenterId), selector: .persistent), let key = info.authKey else {
            return nil
        }
        return AccountBackupData(masterDatacenterId: datacenterId, peerId: data.user.peerId.toInt64(), masterDatacenterKey: key, masterDatacenterKeyId: info.authKeyId, notificationEncryptionKeyId: nil, notificationEncryptionKey: nil, additionalDatacenterKeys: [:], isBot: true)
    }
    |> `catch` { failure -> Signal<AccountBackupData?, PingoBotError> in
        // The bot lives in another data centre.
        guard let datacenterId = failure.0, mayMove else {
            return .fail(failure.1)
        }
        return account.changedMasterDatacenterId(accountManager: accountManager, masterDatacenterId: datacenterId)
        |> castError(PingoBotError.self)
        |> mapToSignal { moved -> Signal<AccountBackupData?, PingoBotError> in
            return pingoLogInBot(accountManager: accountManager, account: moved, token: token, mayMove: false)
            |> map(Optional.init)
        }
    }
    |> mapToSignal { data -> Signal<AccountBackupData, PingoBotError> in
        return data.flatMap { .single($0) } ?? .fail(.generic)
    }
}

/// Logs in as a bot in a temporary place of its own and returns the login keys; `pingoAddAccounts` then opens them.
public func pingoBotSession(accountManager: AccountManager<TelegramAccountManagerTypes>, networkArguments: NetworkInitializationArguments, token: String) -> Signal<AccountBackupData, PingoBotError> {
    return deferred { () -> Signal<AccountBackupData, PingoBotError> in
        var random = SystemRandomNumberGenerator()
        func bytes(_ count: Int) -> Data {
            return Data((0 ..< count).map { _ in UInt8.random(in: 0 ... 255, using: &random) })
        }
        guard let key = ValueBoxEncryptionParameters.Key(data: bytes(32)), let salt = ValueBoxEncryptionParameters.Salt(data: bytes(16)) else {
            return .fail(.generic)
        }
        let rootPath = NSTemporaryDirectory() + "pingo-bot-\(UUID().uuidString)"
        return accountWithId(accountManager: accountManager, networkArguments: networkArguments, id: generateAccountRecordId(), encryptionParameters: ValueBoxEncryptionParameters(forceEncryptionIfNoSet: true, key: key, salt: salt), supplementary: true, isSupportUser: false, rootPath: rootPath, beginWithTestingEnvironment: false, backupData: nil, auxiliaryMethods: AccountAuxiliaryMethods(fetchResource: { _, _, _, _ in
            return nil
        }, fetchResourceMediaReferenceHash: { _ in
            return .single(nil)
        }, prepareSecretThumbnailData: { _ in
            return nil
        }, backgroundUpload: { _, _, _ in
            return .single(nil)
        }))
        |> castError(PingoBotError.self)
        |> mapToSignal { result -> Signal<AccountBackupData, PingoBotError> in
            guard case let .unauthorized(account) = result else {
                return .complete()
            }
            return pingoLogInBot(accountManager: accountManager, account: account, token: token, mayMove: true)
        }
        |> take(1)
        |> timeout(40.0, queue: Queue.concurrentDefaultQueue(), alternate: .fail(.generic))
        |> afterDisposed {
            // The database is closed a moment later.
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5.0) {
                try? FileManager.default.removeItem(atPath: rootPath)
            }
        }
    }
}
