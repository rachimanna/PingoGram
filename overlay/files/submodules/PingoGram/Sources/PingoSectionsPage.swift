import UIKit

/// Cards with a heading above and a note below. What is in them is decided by the one who opens the page.
public final class PingoSectionsPage: PingoPage {
    public struct Item {
        let row: PingoRow
        let onOpen: (() -> Void)?
        let onToggle: ((Bool) -> Void)?
        let onDelete: (() -> Void)?

        public init(_ row: PingoRow, onOpen: (() -> Void)? = nil, onToggle: ((Bool) -> Void)? = nil, onDelete: (() -> Void)? = nil) {
            self.row = row
            self.onOpen = onOpen
            self.onToggle = onToggle
            self.onDelete = onDelete
        }
    }

    public struct Section {
        let title: String?
        let items: [Item]
        let note: String?

        public init(title: String? = nil, items: [Item] = [], note: String? = nil) {
            self.title = title
            self.items = items
            self.note = note
        }
    }

    private struct Part {
        let title = UILabel(), note = UILabel()
        let card = PingoCardView()
    }

    private var parts: [Part] = []

    public var sections: [Section] = [] {
        didSet {
            self.reload(animated: oldValue.count == self.sections.count)
        }
    }

    override public init(title: String, isDark: Bool) {
        super.init(title: title, isDark: isDark)
    }

    required init?(coder: NSCoder) { return nil }

    override func reload(animated: Bool) {
        while self.parts.count < self.sections.count {
            let part = Part()
            part.title.font = .systemFont(ofSize: 17, weight: .semibold)
            part.title.accessibilityTraits = .header
            part.note.font = .systemFont(ofSize: 14)
            part.note.numberOfLines = 0
            self.scroll.addSubview(part.title)
            self.scroll.addSubview(part.note)
            self.addGlass(part.card)
            self.parts.append(part)
        }
        for (i, part) in self.parts.enumerated() {
            let section = i < self.sections.count ? self.sections[i] : Section()
            part.title.text = section.title
            part.title.textColor = self.style.text
            part.title.isHidden = section.title == nil
            part.note.text = section.note
            part.note.textColor = self.style.secondary
            part.note.isHidden = section.note == nil
            part.card.isHidden = section.items.isEmpty
            part.card.update(section.items.map { $0.row }, style: self.style, animated: animated) { r, row in
                row.onOpen = section.items[r].onOpen
                row.onToggle = section.items[r].onToggle
                row.onDelete = section.items[r].onDelete
            }
        }
        self.relayout()
    }

    override func layoutContent(x: CGFloat, y: CGFloat, width: CGFloat, screen: CGSize) -> CGFloat {
        var y = y + 24
        for part in self.parts.prefix(self.sections.count) {
            if !part.title.isHidden {
                part.title.frame = CGRect(x: x + 18, y: y, width: width - 36, height: 22)
                y += 30
            }
            if !part.card.isHidden {
                let height = part.card.layout(width: width)
                part.card.frame = CGRect(x: x, y: y, width: width, height: height)
                y += height
            }
            if !part.note.isHidden {
                let height = ceil(part.note.sizeThatFits(CGSize(width: width - 36, height: .greatestFiniteMagnitude)).height)
                part.note.frame = CGRect(x: x + 18, y: y + 8, width: width - 36, height: height)
                y += height + 8
            }
            y += 26
        }
        return y
    }
}
