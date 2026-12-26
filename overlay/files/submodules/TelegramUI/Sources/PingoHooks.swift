import Foundation
import UIKit
import Display
import TelegramCore
import AccountContext
import PresentationDataUtils
import TelegramPresentationData
import AppBundle
import SwiftSignalKit
import PingoGram

/// Connects the parts of Telegram that cannot see PingoGram. Called once, right after its settings are opened.
func pingoConnect() {
    PingoAssets.url = { name, type in
        return getAppBundle().path(forResource: name, ofType: type).map { URL(fileURLWithPath: $0) }
    }
    PingoDeletedMessages.current = PingoDeletedMessages(shouldKeep: { isSecretChat, isDisappearing, isMine, isAutoDelete in
        guard let core = PingoCore.shared else {
            return false
        }
        var facts: PingoCore.DeletionFacts = []
        if isSecretChat { facts.insert(.secretChat) }
        if isDisappearing { facts.insert(.disappearing) }
        if isMine { facts.insert(.deletedByMe) }
        if isAutoDelete { facts.insert(.autoDelete) }
        return core.shouldKeepDeleted(facts)
    }, mark: { account, peer, namespace, id, time in
        guard let old = PingoCore.shared?.markDeleted(account: account, peer: peer, space: namespace, id: id, at: time) else {
            return nil
        }
        return (peer: old.peer, namespace: old.space, id: old.id)
    }, isMarked: { account, peer, namespace, id in
        return PingoCore.shared?.deletionTime(account: account, peer: peer, space: namespace, id: id) != nil
    }, marked: { account, peer in
        return PingoCore.shared?.deleted(account: account, peer: peer).map { (namespace: $0.space, id: $0.id) } ?? []
    }, forget: { account, peer, namespace, id in
        PingoCore.shared?.forgetDeleted(account: account, peer: peer, space: namespace, id: id)
    })
    PingoGhost.install { trace in
        guard let core = PingoCore.shared else {
            return false
        }
        switch trace {
        case .online: return core.isOn(.ghostOnline)
        case .read: return core.isOn(.ghostRead)
        case .typing: return core.isOn(.ghostTyping)
        case .stories: return core.isOn(.ghostStories)
        case .screenshots: return core.isOn(.ghostScreenshots)
        }
    }
    PingoRestrictions.install(PingoRestrictions(keepsOneshot: { isSecretChat, isViewOnce, hasTimer, isMine in
        var facts: PingoCore.OneshotFacts = []
        if isSecretChat { facts.insert(.secretChat) }
        if isViewOnce { facts.insert(.oneTime) }
        if hasTimer { facts.insert(.selfDestructTimer) }
        if isMine { facts.insert(.sentByMe) }
        return PingoCore.shared?.shouldKeepOneshot(facts) == true
    }, allowsStory: { isForwardingDisabled, isCloseFriends in
        var facts: PingoCore.StoryFacts = []
        if isForwardingDisabled { facts.insert([.forbidsCopy, .forbidsForward]) }
        if isCloseFriends { facts.insert(.closeFriends) }
        return PingoCore.shared?.allowStoryCapture(facts) == true
    }, allowsProtected: { isSecretChat in
        var facts: PingoCore.ProtectedFacts = [.noForwards]
        if isSecretChat { facts.insert(.secretChat) }
        return PingoCore.shared?.allowProtected(facts) == true
    }))
}

/// Puts the badge behind the camera cutout; it follows the chosen theme.
func pingoShowBadge(window: UIWindow, presentationData: Signal<PresentationData, NoError>) {
    let badge = PingoBadgeView(window: window)
    let _ = (presentationData
    |> deliverOnMainQueue).start(next: { [weak badge] presentationData in
        badge?.setDark(presentationData.theme.overallDarkAppearance)
    })
}

/// A chat behind Face ID opens only after Face ID agrees. True when `params` has to wait for that.
func pingoHoldsChat(_ params: NavigateToChatControllerParams) -> Bool {
    guard let core = PingoCore.shared, core.isLocked(peer: params.chatLocation.peerId.toInt64()) else {
        return false
    }
    PingoFaceID.ask("Открыть чат") { answer in
        switch answer {
        case .allowed:
            core.unlockChats()
            navigateToChatControllerImpl(params)
        case .refused:
            break
        case .unavailable:
            let strings = params.context.sharedContext.currentPresentationData.with { $0 }.strings
            params.context.sharedContext.presentGlobalController(textAlertController(context: params.context, title: "Чат закрыт", text: "Чтобы открыть его, включите на iPhone код-пароль или Face ID.", actions: [TextAlertAction(type: .defaultAction, title: strings.Common_OK, action: {})]), nil)
        }
    }
    return true
}

/// Keeps the invisible mark at the end of the user's own "О себе": other PingoGram users see the badge by it.
func pingoKeepMark(context: AccountContext) -> Disposable {
    let peerId = context.account.peerId
    // Texts already sent in this session. If Telegram ever refuses the mark, it is not sent over and over.
    var sent = Set<String>()
    // First the real text from the server: writing over one that is merely not loaded yet would erase it.
    return (context.engine.peers.fetchAndUpdateCachedPeerData(peerId: peerId)
    |> filter { $0 }
    |> take(1)
    |> mapToSignal { _ in
        return context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.AboutText(id: peerId))
    }
    |> deliverOnMainQueue).start(next: { about in
        guard case let .known(value) = about else {
            return
        }
        let text = value ?? ""
        let marked = PingoMark.adding(to: text, limit: Int(context.userLimits.maxAboutLength))
        guard marked != text, sent.insert(text).inserted else {
            return
        }
        let _ = context.engine.accountData.updateAbout(about: marked).startStandalone()
    })
}
