import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramCore
import AccountContext
import TelegramPresentationData
import PingoGram

/// `about` is the text as Telegram keeps it, with the invisible mark.
public func pingoIsUsed(by peer: EnginePeer?, about: String?) -> Bool {
    guard case let .user(user) = peer, user.botInfo == nil, !user.isDeleted else {
        return false
    }
    return PingoMark.isIn(about)
}

/// Opens "… пользуется PingoGram". `name` is nil in the user's own profile.
public func pingoShowProfileSheet(context: AccountContext, name: String?) {
    let isDark = context.sharedContext.currentPresentationData.with { $0 }.theme.overallDarkAppearance
    context.sharedContext.mainWindow?.present(PingoProfileSheetController(name: name, isDark: isDark), on: .root)
}

private final class PingoProfileSheetController: ViewController {
    private let sheet: PingoProfileSheet

    init(name: String?, isDark: Bool) {
        self.sheet = PingoProfileSheet(name: name, isDark: isDark)
        super.init(navigationBarPresentationData: nil)
        self.statusBar.statusBarStyle = .Ignore
        self.blocksBackgroundWhenInOverlay = true
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.view.addSubview(self.sheet)
        self.displayNodeDidLoad()
        self.sheet.closed = { [weak self] in
            self?.presentingViewController?.dismiss(animated: false)
        }
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.sheet.update(size: layout.size, insets: UIEdgeInsets(top: 0.0, left: layout.safeInsets.left, bottom: layout.intrinsicInsets.bottom, right: layout.safeInsets.right))
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.sheet.open()
    }
}
