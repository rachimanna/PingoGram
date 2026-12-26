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
    }, mark: { peer, namespace, id, time in
        guard let old = PingoCore.shared?.markDeleted(peer: peer, space: namespace, id: id, at: time) else {
            return nil
        }
        return (peer: old.peer, namespace: old.space, id: old.id)
    })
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
