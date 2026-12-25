import UIKit

/// One list with a field to add to it: filter words or quick replies.
public final class PingoListPage: PingoPage, UITextFieldDelegate {
    public enum Kind {
        case filterWords
        case replies
    }

    private let core: PingoCore
    private let kind: Kind
    private let entry = PingoCardView()
    private let list = PingoCardView()
    private let field = UITextField()
    private let add = UIButton(type: .system)
    private let note = UILabel()
    private var message: String?

    public init(core: PingoCore, kind: Kind, isDark: Bool) {
        self.core = core
        self.kind = kind
        super.init(title: kind == .filterWords ? "Фильтр по словам" : "Быстрые ответы", isDark: isDark)
        self.addGlass(self.entry)
        self.addGlass(self.list)
        self.field.font = .systemFont(ofSize: 17)
        self.field.returnKeyType = .done
        self.field.delegate = self
        self.field.autocapitalizationType = kind == .filterWords ? .none : .sentences
        self.field.addTarget(self, action: #selector(self.typed), for: .editingChanged)
        self.add.setImage(UIImage(systemName: "plus.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 24)), for: .normal)
        self.add.tintColor = color(0x2fae76)
        self.add.accessibilityLabel = "Добавить"
        self.add.addTarget(self, action: #selector(self.addPressed), for: .touchUpInside)
        self.entry.content.addSubview(self.field)
        self.entry.content.addSubview(self.add)
        self.note.font = .systemFont(ofSize: 14)
        self.note.numberOfLines = 0
        self.scroll.addSubview(self.note)
        self.reload(animated: false)
    }

    required init?(coder: NSCoder) { return nil }

    private var items: [String] {
        return self.kind == .filterWords ? self.core.filterRules : self.core.replies
    }

    override func reload(animated: Bool) {
        self.field.textColor = self.style.text
        self.field.keyboardAppearance = self.style.isDark ? .dark : .light
        self.field.attributedPlaceholder = NSAttributedString(string: self.kind == .filterWords ? "Новое слово" : "Новый ответ", attributes: [.foregroundColor: self.style.secondary])
        self.note.textColor = self.style.secondary
        self.note.text = self.message ?? (self.kind == .filterWords ? "Сообщения с этими словами не будут видны в чатах." : "Нажмите на фразу, чтобы скопировать её и вставить в чат.")
        self.add.isEnabled = !(self.field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let items = self.items
        self.list.isHidden = items.isEmpty
        self.list.update(items.map { PingoRow(title: $0, trailing: .delete, opens: self.kind == .replies) }, style: self.style, animated: animated) { i, row in
            row.onOpen = { [weak self] in
                UIPasteboard.general.string = items[i]
                UISelectionFeedbackGenerator().selectionChanged()
                self?.message = "Скопировано. Теперь вставьте в чат."
                self?.reload(animated: true)
            }
            row.onDelete = { [weak self] in
                guard let self else {
                    return
                }
                _ = self.kind == .filterWords ? self.core.removeFilterRule(at: i) : self.core.removeReply(at: i)
                self.message = nil
                self.reload(animated: true)
            }
        }
        self.relayout()
    }

    override func layoutContent(x: CGFloat, y: CGFloat, width: CGFloat, screen: CGSize) -> CGFloat {
        var y = y + 24
        self.entry.frame = CGRect(x: x, y: y, width: width, height: 56)
        self.field.frame = CGRect(x: 18, y: 0, width: width - 18 - 56, height: 56)
        self.add.frame = CGRect(x: width - 52, y: 6, width: 44, height: 44)
        y += 56 + 10
        let noteHeight = ceil(self.note.sizeThatFits(CGSize(width: width - 36, height: .greatestFiniteMagnitude)).height)
        self.note.frame = CGRect(x: x + 18, y: y, width: width - 36, height: noteHeight)
        y += noteHeight + 24
        if !self.list.isHidden {
            let height = self.list.layout(width: width)
            self.list.frame = CGRect(x: x, y: y, width: width, height: height)
            y += height
        }
        return y
    }

    @objc private func typed() {
        self.message = nil
        self.reload(animated: false)
    }

    @objc private func addPressed() {
        let text = (self.field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return
        }
        let added = self.kind == .filterWords ? self.core.addFilterRule(text) : self.core.addReply(text)
        if added {
            self.field.text = ""
            self.message = nil
        } else {
            self.message = "Не добавлено: такое уже есть в списке, текст слишком длинный или список полон."
        }
        self.reload(animated: true)
    }

    public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        self.addPressed()
        return false
    }
}
