// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_page.h"

#include <QtGui/QKeyEvent>
#include <QtGui/QLinearGradient>
#include <QtGui/QMouseEvent>
#include <QtGui/QPainter>
#include <QtGui/QWheelEvent>
#include <QtWidgets/QLineEdit>

#include <algorithm>
#include <array>
#include <cmath>
#include <utility>

namespace PingoGram {
namespace {

constexpr auto kOpenTime = 260.;
constexpr auto kSwitchTime = 140.;
constexpr auto kFlakes = 52;
constexpr auto kCrystals = 10;

[[nodiscard]] double Ease(double t) {
	return 1. - std::pow(1. - std::clamp(t, 0., 1.), 3.);
}

// The same number for the same flake every time, 0 to 1.
[[nodiscard]] double Chance(int which, int what) {
	const auto value = std::sin(which * 127.1 + what * 311.7) * 43758.5453;
	return value - std::floor(value);
}

} // namespace

struct Page::Colors {
	QColor card;
	QColor text;
	QColor note;
	QColor line;
	QColor over;
	QColor accent;
	QColor off;
	QColor back;
};

Page::Page(
	QWidget *parent,
	PageLook look,
	std::vector<PageSection> sections,
	std::function<void()> close)
: QWidget(parent)
, _look(std::move(look))
, _sections(std::move(sections))
, _close(std::move(close))
, _crystals(Picture("pingo-snow.png"))
, _from(_sections.size(), 0.)
, _photos(_sections.size()) {
	setMouseTracking(true);
	setFocusPolicy(Qt::StrongFocus);
	setAttribute(Qt::WA_OpaquePaintEvent);
	setAccessibleName(QStringLiteral("PingoGram"));

	_field = new QLineEdit(this);
	_field->hide();
	_field->setFrame(false);
	_field->setMaxLength(200);
	_field->setFont(font(15));
	const auto c = colors();
	_field->setStyleSheet(QStringLiteral(
		"QLineEdit { background: transparent; border: none; color: %1; "
		"selection-background-color: %2; selection-color: #ffffff; }"
	).arg(c.text.name(), c.accent.name()));
	auto palette = _field->palette();
	palette.setColor(QPalette::PlaceholderText, c.note);
	_field->setPalette(palette);
	connect(_field, &QLineEdit::returnPressed, this, [=, this] { addWord(); });
	connect(_field, &QLineEdit::textChanged, this, [=, this] { update(); });

	_clock.start();
	connect(&_timer, &QTimer::timeout, this, [=, this] { tick(); });
	_from[_open] = 1.;
	layoutCard();
}

Page::~Page() = default;

double Page::px(double value) const {
	return value * _look.scale * _fit;
}

QFont Page::font(double size, bool semibold) const {
	auto result = semibold ? _look.semibold : _look.regular;
	result.setPixelSize(std::max(int(std::lround(px(size))), 1));
	return result;
}

Page::Colors Page::colors() const {
	return _look.dark ? Colors{
		.card = QColor(0x16, 0x22, 0x38),
		.text = QColor(0xff, 0xff, 0xff),
		.note = QColor(0xa3, 0xb1, 0xc6),
		.line = QColor(0x2c, 0x3a, 0x54),
		.over = QColor(0x1e, 0x2c, 0x46),
		.accent = QColor(0x3e, 0x9b, 0xff),
		.off = QColor(0x4a, 0x59, 0x73),
		.back = QColor(0x0c, 0x14, 0x20),
	} : Colors{
		.card = QColor(0xff, 0xff, 0xff),
		.text = QColor(0x0b, 0x14, 0x20),
		.note = QColor(0x5f, 0x69, 0x75),
		.line = QColor(0xe6, 0xea, 0xef),
		.over = QColor(0xf3, 0xf6, 0xf9),
		.accent = QColor(0x00, 0x6f, 0xd6),
		.off = QColor(0xc9, 0xd0, 0xd9),
		.back = QColor(0x0c, 0x14, 0x20),
	};
}

bool Page::wide() const {
	return width() >= px(980);
}

// A narrow window has a line at the top for the way back.
double Page::headerHeight() const {
	return wide() ? 0. : px(52);
}

double Page::stripSize() const {
	return wide()
		? std::clamp(width() * 0.11, px(136), px(200))
		: px(48);
}

QSizeF Page::openSize() const {
	const auto others = stripSize() * (int(_sections.size()) - 1);
	return wide()
		? QSizeF(width() - others, height())
		: QSizeF(width(), std::max(height() - headerHeight() - others, 1.));
}

double Page::openness(int section) const {
	const auto to = (section == _open) ? 1. : 0.;
	return _from[section] + (to - _from[section]) * Ease(_moved);
}

QRectF Page::sectionRect(int section) const {
	const auto strip = stripSize();
	const auto open = wide() ? openSize().width() : openSize().height();
	const auto size = [&](int index) {
		return strip + (open - strip) * openness(index);
	};
	auto from = headerHeight();
	for (auto i = 0; i != section; ++i) {
		from += size(i);
	}
	const auto last = (section + 1 == int(_sections.size()));
	const auto till = last
		? double(wide() ? width() : height())
		: std::round(from + size(section));
	from = std::round(from);
	return wide()
		? QRectF(from, 0., till - from, height())
		: QRectF(0., from, width(), till - from);
}

QRectF Page::closeRect() const {
	return wide()
		? QRectF(px(24), px(24), px(44), px(44))
		: QRectF(px(4), px(4), px(44), px(44));
}

double Page::fixedHeight() const {
	return !_list
		? 0.
		: (px(60) + (_list->add ? px(56) : 0.));
}

QRectF Page::cardRect() const {
	const auto size = openSize();
	const auto rect = wide()
		? QRectF(sectionRect(_open).topLeft(), size)
		: QRectF(QPointF(0., sectionRect(_open).y()), size);
	const auto margin = px(wide() ? 32 : 12);
	const auto above = px(wide() ? 206 : 104);
	const auto cardWidth = std::min(px(520), rect.width() - 2 * margin);
	const auto cardHeight = std::min(
		fixedHeight() + _contentHeight + px(16),
		std::max(rect.height() - above - margin, px(120)));
	const auto left = wide()
		? (rect.x() + margin)
		: (rect.x() + (rect.width() - cardWidth) / 2.);
	return QRectF(
		std::round(left),
		std::round(rect.bottom() - margin - cardHeight),
		std::round(cardWidth),
		std::round(cardHeight));
}

QRectF Page::listArea() const {
	const auto card = cardRect();
	return card.adjusted(0., px(8) + fixedHeight(), 0., -px(8));
}

QRectF Page::backRect() const {
	const auto card = cardRect();
	return QRectF(card.x() + px(8), card.y() + px(12), px(44), px(44));
}

QRectF Page::addRect() const {
	const auto card = cardRect();
	return QRectF(
		card.right() - px(24) - px(92),
		card.y() + px(8) + px(56),
		px(92),
		px(44));
}

Pet::Edge Page::edge() const {
	const auto card = cardRect();
	return {
		.left = card.x() + px(14),
		.top = card.y() + px(1),
		.width = card.width() - px(28),
		.scale = px(wide() ? 1.5 : 1.),
		.snow = px(wide() ? 1.15 : 1.),
	};
}

double Page::maxScroll() const {
	return std::max(_contentHeight - listArea().height(), 0.);
}

bool Page::rowEnabled(int index) const {
	const auto &row = _sections[_open].rows[index];
	return !row.enabled || row.enabled();
}

QRectF Page::spotRect(Spot spot) const {
	switch (spot.type) {
	case Spot::Type::Close: return closeRect();
	case Spot::Type::Section: return sectionRect(spot.index);
	case Spot::Type::Back: return backRect();
	case Spot::Type::Add: return addRect();
	case Spot::Type::Row:
	case Spot::Type::Item: {
		const auto area = listArea();
		return (spot.index < int(_lines.size()))
			? _lines[spot.index].rect.translated(area.x(), area.y() - _scroll)
			: QRectF();
	}
	default: return QRectF();
	}
}

Page::Spot Page::spotAt(QPointF point) const {
	if (closeRect().contains(point)) {
		return { Spot::Type::Close };
	}
	for (auto i = 0; i != int(_sections.size()); ++i) {
		if (i != _open && sectionRect(i).contains(point)) {
			return { Spot::Type::Section, i };
		}
	}
	if (_list && backRect().contains(point)) {
		return { Spot::Type::Back };
	}
	if (_list && _list->add && addRect().contains(point)) {
		return { Spot::Type::Add };
	}
	if (listArea().contains(point)) {
		const auto type = _list ? Spot::Type::Item : Spot::Type::Row;
		for (auto i = 0; i != int(_lines.size()); ++i) {
			const auto spot = Spot{ type, i };
			if (!spotRect(spot).contains(point)) {
				continue;
			} else if (!_list) {
				return rowEnabled(i) ? spot : Spot();
			} else if (_list->choose) {
				return spot;
			}
			// A word goes away only by its cross.
			const auto rect = spotRect(spot);
			return (point.x() >= rect.right() - px(56)) ? spot : Spot();
		}
	}
	return {};
}

// Where the Tab key goes, in order.
std::vector<Page::Spot> Page::stops() const {
	auto result = std::vector<Spot>{ { Spot::Type::Close } };
	for (auto i = 0; i != int(_sections.size()); ++i) {
		if (i != _open) {
			result.push_back({ Spot::Type::Section, i });
			continue;
		}
		if (_list) {
			result.push_back({ Spot::Type::Back });
		}
		for (auto row = 0; row != int(_lines.size()); ++row) {
			if (_list) {
				result.push_back({ Spot::Type::Item, row });
			} else if (rowEnabled(row)) {
				result.push_back({ Spot::Type::Row, row });
			}
		}
	}
	return result;
}

void Page::layoutCard() {
	_lines.clear();
	const auto side = px(24);
	const auto width = cardRect().width();
	auto top = 0.;
	if (_list) {
		_items = _list->items();
		for (auto i = 0; i != int(_items.size()); ++i) {
			_lines.push_back({ QRectF(0., top, width, px(48)) });
			top += px(48);
		}
		if (_items.empty()) {
			top += px(56);
		}
	} else {
		const auto metrics = QFontMetricsF(font(13));
		const auto &rows = _sections[_open].rows;
		_switches.resize(rows.size());
		for (auto i = 0; i != int(rows.size()); ++i) {
			const auto &row = rows[i];
			_switches[i] = (row.get && row.get()) ? 1. : 0.;
			const auto note = row.note.isEmpty()
				? 0.
				: metrics.boundingRect(
					QRectF(0., 0., width - 2 * side - px(64), px(400)),
					Qt::TextWordWrap,
					row.note).height();
			const auto height = std::max(px(note ? 20 : 0) + px(24) + note, px(56));
			_lines.push_back({ QRectF(0., top, width, std::ceil(height)), note });
			top += std::ceil(height);
		}
	}
	_contentHeight = top;
	_scroll = std::clamp(_scroll, 0., maxScroll());
	placeField();
}

void Page::placeField() {
	const auto shown = _list && _list->add && (_moved >= 1.);
	if (shown) {
		const auto card = cardRect();
		_field->setGeometry(QRectF(
			card.x() + px(24),
			card.y() + px(8) + px(56),
			card.width() - px(48) - px(92),
			px(44)).toRect());
	}
	_field->setVisible(shown);
}

void Page::open(int section, bool animated) {
	if (section < 0 || section >= int(_sections.size())) {
		return;
	}
	auto now = std::vector<double>();
	for (auto i = 0; i != int(_sections.size()); ++i) {
		now.push_back(openness(i));
	}
	_from = std::move(now);
	_open = section;
	_moved = (animated && !_look.calm) ? 0. : 1.;
	_list = nullptr;
	_scroll = 0.;
	_over = {};
	if (_focused.type != Spot::Type::Close) {
		_focused = {};
	}
	setFocus();
	layoutCard();
	updateTimer();
	update();
}

bool Page::back() {
	if (!_list) {
		return false;
	}
	_list = nullptr;
	_scroll = 0.;
	_focused = {};
	setFocus();
	layoutCard();
	update();
	return true;
}

void Page::openList(std::shared_ptr<PageList> list) {
	_list = std::move(list);
	_scroll = 0.;
	_focused = {};
	_field->clear();
	_field->setPlaceholderText(_list->hint);
	layoutCard();
	if (_list->add) {
		_field->setFocus();
	}
	if (_list->chosen) {
		reveal({ Spot::Type::Item, _list->chosen() });
	}
	update();
}

void Page::addWord() {
	const auto text = _field->text().trimmed();
	if (!_list || !_list->add || text.isEmpty()) {
		return;
	} else if (_list->add(text)) {
		_field->clear();
		layoutCard();
		scrollTo(maxScroll());
	}
	update();
}

void Page::scrollTo(double value) {
	_scroll = std::clamp(value, 0., maxScroll());
	update(cardRect().toAlignedRect());
}

void Page::reveal(Spot spot) {
	if ((spot.type != Spot::Type::Row && spot.type != Spot::Type::Item)
		|| spot.index < 0
		|| spot.index >= int(_lines.size())) {
		return;
	}
	const auto &rect = _lines[spot.index].rect;
	const auto seen = listArea().height();
	if (rect.top() < _scroll) {
		scrollTo(rect.top());
	} else if (rect.bottom() > _scroll + seen) {
		scrollTo(rect.bottom() - seen);
	}
}

void Page::refresh() {
	if (_look.calm) {
		const auto &rows = _sections[_open].rows;
		for (auto i = 0; i != int(rows.size()); ++i) {
			if (rows[i].get) {
				_switches[i] = rows[i].get() ? 1. : 0.;
			}
		}
	}
	updateTimer();
	update();
}

void Page::activate(Spot spot) {
	switch (spot.type) {
	case Spot::Type::Close: {
		// A copy: the page may be gone before the call ends.
		const auto close = _close;
		close();
	} return;
	case Spot::Type::Section: open(spot.index); return;
	case Spot::Type::Back: back(); return;
	case Spot::Type::Add: addWord(); return;
	case Spot::Type::Row: {
		const auto &row = _sections[_open].rows[spot.index];
		if (row.list) {
			openList(row.list);
		} else if (row.set) {
			row.set(!row.get());
			if (_look.calm) {
				_switches[spot.index] = row.get() ? 1. : 0.;
			}
			updateTimer();
			update();
		}
	} return;
	case Spot::Type::Item: {
		if (_list->choose) {
			_list->choose(spot.index);
		} else if (_list->remove) {
			_list->remove(spot.index);
			_over = {};
			_focused = {};
			layoutCard();
		}
		update();
	} return;
	default: return;
	}
}

void Page::setOver(QPointF point) {
	const auto over = (_moved < 1.) ? Spot() : spotAt(point);
	if (_over != over) {
		_over = over;
		setCursor((over.type == Spot::Type::None)
			? Qt::ArrowCursor
			: Qt::PointingHandCursor);
		update();
	}
}

void Page::mouseMoveEvent(QMouseEvent *e) {
	setOver(e->position());
}

void Page::leaveEvent(QEvent *e) {
	setOver(QPointF(-1., -1.));
}

void Page::mousePressEvent(QMouseEvent *e) {
	if (e->button() == Qt::BackButton) {
		if (!back()) {
			activate({ Spot::Type::Close });
		}
		return;
	} else if (e->button() != Qt::LeftButton) {
		return;
	}
	_keyboard = false;
	_focused = {};
	// A section may be chosen before the last one has opened.
	_pressed = spotAt(e->position());
	if (!_field->isVisible() || !cardRect().contains(e->position())) {
		setFocus();
	}
	update();
}

void Page::mouseReleaseEvent(QMouseEvent *e) {
	const auto pressed = std::exchange(_pressed, Spot());
	if (e->button() == Qt::LeftButton
		&& pressed.type != Spot::Type::None
		&& pressed == spotAt(e->position())) {
		activate(pressed);
	}
}

void Page::wheelEvent(QWheelEvent *e) {
	if (maxScroll() > 0. && cardRect().contains(e->position())) {
		const auto delta = e->pixelDelta().y()
			? double(e->pixelDelta().y())
			: (e->angleDelta().y() * px(48) / 120.);
		scrollTo(_scroll - delta);
		setOver(e->position());
	}
	e->accept();
}

void Page::keyPressEvent(QKeyEvent *e) {
	const auto key = e->key();
	if (key == Qt::Key_Left || key == Qt::Key_Right) {
		open(_open + (key == Qt::Key_Left ? -1 : 1));
	} else if (key == Qt::Key_Up
		|| key == Qt::Key_Down
		|| key == Qt::Key_Tab
		|| key == Qt::Key_Backtab) {
		const auto all = stops();
		const auto count = int(all.size());
		const auto now = std::find(all.begin(), all.end(), _focused);
		const auto forward = (key == Qt::Key_Down || key == Qt::Key_Tab);
		if (now == all.end()) {
			const auto type = _list ? Spot::Type::Item : Spot::Type::Row;
			const auto first = std::find_if(all.begin(), all.end(), [&](
					const Spot &spot) {
				return spot.type == type;
			});
			_focused = (first != all.end()) ? *first : all.front();
		} else {
			const auto index = int(now - all.begin());
			_focused = all[(index + (forward ? 1 : count - 1)) % count];
		}
		_keyboard = true;
		setFocus();
		reveal(_focused);
		update();
	} else if (key == Qt::Key_Space
		|| key == Qt::Key_Return
		|| key == Qt::Key_Enter) {
		if (_focused.type != Spot::Type::None) {
			activate(_focused);
		}
	} else if (key == Qt::Key_Escape) {
		if (!back()) {
			activate({ Spot::Type::Close });
		}
	} else {
		QWidget::keyPressEvent(e);
	}
}

bool Page::event(QEvent *e) {
	const auto type = e->type();
	if (type == QEvent::KeyPress) {
		// Qt would take Tab for itself.
		const auto key = static_cast<QKeyEvent*>(e)->key();
		if (key == Qt::Key_Tab || key == Qt::Key_Backtab) {
			keyPressEvent(static_cast<QKeyEvent*>(e));
			return true;
		}
	} else if (type == QEvent::Show
		|| type == QEvent::Hide
		|| type == QEvent::WindowActivate
		|| type == QEvent::WindowDeactivate) {
		const auto result = QWidget::event(e);
		updateTimer();
		return result;
	}
	return QWidget::event(e);
}

void Page::resizeEvent(QResizeEvent *e) {
	// On a large screen everything is larger, not lost in a corner.
	_fit = std::clamp(
		std::min(width() / 1440., height() / 836.) / _look.scale,
		1.,
		1.6);
	_field->setFont(font(15));
	layoutCard();
}

void Page::updateTimer() {
	const auto &rows = _sections[_open].rows;
	auto quick = (_moved < 1.);
	if (!_list) {
		for (auto i = 0; i != int(_switches.size()); ++i) {
			const auto to = (rows[i].get && rows[i].get()) ? 1. : 0.;
			quick = quick || (_switches[i] != to);
		}
	}
	// Snow falls and Pingo walks only while somebody looks.
	const auto slow = !_look.calm && isVisible() && isActiveWindow();
	if (!quick && !slow) {
		_timer.stop();
		return;
	}
	const auto interval = quick ? 15 : 33;
	if (!_timer.isActive() || _timer.interval() != interval) {
		if (!_timer.isActive()) {
			_last = _clock.elapsed();
		}
		_timer.start(interval);
	}
}

void Page::tick() {
	const auto now = _clock.elapsed();
	const auto passed = double(now - std::exchange(_last, now));
	if (_moved < 1.) {
		_moved = std::min(_moved + passed / kOpenTime, 1.);
		if (_moved >= 1.) {
			placeField();
		}
		update();
	} else {
		if (!_list) {
			const auto &rows = _sections[_open].rows;
			for (auto i = 0; i != int(_switches.size()); ++i) {
				const auto to = (rows[i].get && rows[i].get()) ? 1. : 0.;
				if (_switches[i] != to) {
					const auto by = passed / kSwitchTime;
					_switches[i] = (to > _switches[i])
						? std::min(_switches[i] + by, to)
						: std::max(_switches[i] - by, to);
				}
			}
		}
		update(sectionRect(_open).toAlignedRect());
	}
	updateTimer();
}

const QPixmap &Page::photo(int section) {
	const auto ratio = devicePixelRatioF();
	const auto size = (openSize() * ratio).toSize();
	if (_photoSize != size) {
		_photoSize = size;
		std::fill(_photos.begin(), _photos.end(), QPixmap());
	}
	auto &result = _photos[section];
	if (!result.isNull() || size.isEmpty()) {
		return result;
	}
	const auto &from = _sections[section];
	const auto night = _look.dark && from.night;
	const auto image = Picture(night ? from.night : from.photo).toImage();
	const auto scale = std::max(
		size.width() / double(image.width()),
		size.height() / double(image.height()));
	const auto seen = QSizeF(size) / scale;
	result = QPixmap(size);
	auto p = QPainter(&result);
	p.setRenderHint(QPainter::SmoothPixmapTransform);
	p.drawImage(
		QRectF(QPointF(), QSizeF(size)),
		image,
		QRectF(QPointF(
			(image.width() - seen.width()) * from.focus.x(),
			(image.height() - seen.height()) * from.focus.y()), seen));
	if (_look.dark && !night) {
		p.fillRect(result.rect(), QColor(8, 16, 36, 110));
	}
	p.end();
	result.setDevicePixelRatio(ratio);
	return result;
}

void Page::paintFocus(QPainter &p, QRectF rect, double radius) {
	auto pen = QPen(QColor(0x3e, 0x9b, 0xff));
	pen.setWidthF(px(2));
	p.setPen(pen);
	p.setBrush(Qt::NoBrush);
	const auto by = px(1);
	p.drawRoundedRect(rect.adjusted(by, by, -by, -by), radius, radius);
}

void Page::paintBackArrow(QPainter &p, QPointF center, double size) {
	auto pen = p.pen();
	pen.setWidthF(px(2));
	pen.setCapStyle(Qt::RoundCap);
	pen.setJoinStyle(Qt::RoundJoin);
	p.setPen(pen);
	p.setBrush(Qt::NoBrush);
	const auto points = std::array{
		center + QPointF(size / 4., -size / 2.),
		center + QPointF(-size / 4., 0.),
		center + QPointF(size / 4., size / 2.),
	};
	p.drawPolyline(points.data(), int(points.size()));
}

void Page::paintSwitch(QPainter &p, QRectF rect, double on, bool enabled) {
	const auto c = colors();
	const auto way = Ease(on);
	const auto green = QColor(0x2f, 0xb5, 0x53);
	const auto mix = [&](int a, int b) {
		return int(std::lround(a + (b - a) * way));
	};
	const auto opacity = p.opacity();
	p.setOpacity(opacity * (enabled ? 1. : 0.45));
	p.setPen(Qt::NoPen);
	p.setBrush(QColor(
		mix(c.off.red(), green.red()),
		mix(c.off.green(), green.green()),
		mix(c.off.blue(), green.blue())));
	p.drawRoundedRect(rect, rect.height() / 2., rect.height() / 2.);
	const auto knob = rect.height() - px(4);
	p.setBrush(Qt::white);
	p.drawEllipse(QRectF(
		rect.x() + px(2) + (rect.width() - rect.height()) * way,
		rect.y() + px(2),
		knob,
		knob));
	p.setOpacity(opacity);
}

void Page::paintRow(QPainter &p, const Line &line, int index) {
	const auto c = colors();
	const auto &row = _sections[_open].rows[index];
	const auto enabled = rowEnabled(index);
	const auto spot = Spot{ Spot::Type::Row, index };
	const auto side = px(24);
	if (_over == spot || _pressed == spot) {
		p.fillRect(line.rect, c.over);
	}
	if (index > 0) {
		p.fillRect(QRectF(
			side,
			line.rect.y(),
			line.rect.width() - 2 * side,
			std::max(std::round(px(1)), 1.)), c.line);
	}
	const auto opacity = p.opacity();
	auto right = line.rect.right() - side;
	const auto middle = line.rect.center().y();
	if (row.list) {
		p.setPen(c.note);
		p.save();
		p.translate(right - px(3), middle);
		p.scale(-1., 1.);
		paintBackArrow(p, QPointF(), px(10));
		p.restore();
		right -= px(18);
	} else if (row.set) {
		const auto rect = QRectF(right - px(44), middle - px(12), px(44), px(24));
		paintSwitch(p, rect, _switches[index], enabled);
		right = rect.x() - px(12);
	}
	p.setOpacity(opacity * (enabled ? 1. : 0.5));
	if (row.value) {
		const auto value = row.value();
		const auto big = QFontMetricsF(font(15));
		const auto width = std::min(
			std::ceil(big.horizontalAdvance(value)) + 1.,
			line.rect.width() / 2.);
		p.setFont(font(15));
		p.setPen(c.note);
		p.drawText(
			QRectF(right - width, line.rect.y(), width, line.rect.height()),
			Qt::AlignVCenter | Qt::AlignRight,
			big.elidedText(value, Qt::ElideRight, width));
		right -= width + px(12);
	}
	const auto titleHeight = px(22);
	const auto top = middle - (titleHeight + line.noteHeight) / 2.;
	p.setFont(font(16));
	p.setPen(c.text);
	p.drawText(
		QRectF(side, top, right - side, titleHeight),
		Qt::AlignVCenter | Qt::AlignLeft,
		QFontMetricsF(p.font()).elidedText(
			row.title,
			Qt::ElideRight,
			right - side));
	if (line.noteHeight > 0.) {
		p.setFont(font(13));
		p.setPen(c.note);
		p.drawText(
			QRectF(
				side,
				top + titleHeight,
				line.rect.width() - 2 * side - px(64),
				line.noteHeight + px(2)),
			Qt::TextWordWrap,
			row.note);
	}
	p.setOpacity(opacity);
	if (_keyboard && _focused == spot) {
		paintFocus(p, line.rect.adjusted(px(8), px(2), -px(8), -px(2)), px(10));
	}
}

void Page::paintItem(QPainter &p, const Line &line, int index) {
	const auto c = colors();
	const auto spot = Spot{ Spot::Type::Item, index };
	const auto side = px(24);
	const auto middle = line.rect.center().y();
	if (_list->choose && (_over == spot || _pressed == spot)) {
		p.fillRect(line.rect, c.over);
	}
	if (index > 0) {
		p.fillRect(QRectF(
			side,
			line.rect.y(),
			line.rect.width() - 2 * side,
			std::max(std::round(px(1)), 1.)), c.line);
	}
	auto pen = QPen(c.note);
	pen.setWidthF(px(2));
	pen.setCapStyle(Qt::RoundCap);
	pen.setJoinStyle(Qt::RoundJoin);
	p.setBrush(Qt::NoBrush);
	const auto center = QPointF(line.rect.right() - side - px(8), middle);
	if (_list->remove) {
		pen.setColor((_over == spot) ? c.text : c.note);
		p.setPen(pen);
		const auto by = px(5);
		p.drawLine(center + QPointF(-by, -by), center + QPointF(by, by));
		p.drawLine(center + QPointF(by, -by), center + QPointF(-by, by));
	} else if (_list->chosen && _list->chosen() == index) {
		pen.setColor(c.accent);
		pen.setWidthF(px(2.5));
		p.setPen(pen);
		const auto points = std::array{
			center + QPointF(-px(7), 0.),
			center + QPointF(-px(2), px(5)),
			center + QPointF(px(7), -px(5)),
		};
		p.drawPolyline(points.data(), int(points.size()));
	}
	const auto width = line.rect.width() - 2 * side - px(32);
	p.setFont(font(16));
	p.setPen(c.text);
	const auto metrics = QFontMetricsF(p.font());
	const auto text = metrics.elidedText(_items[index], Qt::ElideRight, width);
	const auto rect = QRectF(side, line.rect.y(), width, line.rect.height());
	p.drawText(rect, Qt::AlignVCenter | Qt::AlignLeft, text);
	if (_list->note) {
		const auto skip = metrics.horizontalAdvance(text) + px(10);
		p.setFont(font(13));
		p.setPen(c.note);
		p.drawText(
			rect.adjusted(skip, px(1), 0., px(1)),
			Qt::AlignVCenter | Qt::AlignLeft,
			_list->note(index));
	}
	if (_keyboard && _focused == spot) {
		paintFocus(p, line.rect.adjusted(px(8), px(2), -px(8), -px(2)), px(10));
	}
}

void Page::paintCard(QPainter &p, double opacity) {
	const auto c = colors();
	const auto card = cardRect();
	const auto radius = px(20);
	p.setOpacity(opacity);

	// A soft shadow under it: a few outlines, each a little wider and lower.
	p.setPen(Qt::NoPen);
	p.setBrush(QColor(12, 30, 54, 9));
	for (auto i = 1; i != 7; ++i) {
		const auto by = px(i * 3);
		p.drawRoundedRect(
			card.adjusted(-by, -by / 2., by, by * 1.5),
			radius + by,
			radius + by);
	}
	p.setBrush(c.card);
	p.drawRoundedRect(card, radius, radius);

	if (_list) {
		const auto rect = backRect();
		if (_over.type == Spot::Type::Back) {
			p.setPen(Qt::NoPen);
			p.setBrush(c.over);
			p.drawEllipse(rect);
		}
		p.setPen(c.text);
		paintBackArrow(p, rect.center(), px(14));
		if (_keyboard && _focused.type == Spot::Type::Back) {
			paintFocus(p, rect, rect.width() / 2.);
		}
		p.setFont(font(18, true));
		p.setPen(c.text);
		p.drawText(
			QRectF(rect.right() + px(6), rect.y(), card.width() - px(90), rect.height()),
			Qt::AlignVCenter | Qt::AlignLeft,
			_list->title);
		if (_list->add) {
			const auto field = QRectF(_field->geometry());
			const auto ready = !_field->text().trimmed().isEmpty();
			p.setFont(font(15, true));
			p.setPen(ready ? c.accent : c.note);
			p.drawText(
				addRect(),
				Qt::AlignVCenter | Qt::AlignRight,
				QStringLiteral("Добавить"));
			p.fillRect(QRectF(
				card.x() + px(24),
				field.bottom() + px(2),
				card.width() - px(48),
				std::max(std::round(px(_field->hasFocus() ? 2 : 1)), 1.)),
				_field->hasFocus() ? c.accent : c.off);
		}
	}

	const auto area = listArea();
	p.save();
	p.setClipRect(area, Qt::IntersectClip);
	p.translate(area.x(), area.y() - _scroll);
	for (auto i = 0; i != int(_lines.size()); ++i) {
		const auto &line = _lines[i];
		if (line.rect.bottom() < _scroll
			|| line.rect.top() > _scroll + area.height()) {
			continue;
		} else if (_list) {
			paintItem(p, line, i);
		} else {
			paintRow(p, line, i);
		}
	}
	if (_list && _items.empty()) {
		p.setFont(font(15));
		p.setPen(c.note);
		p.drawText(
			QRectF(px(24), 0., area.width() - px(48), px(56)),
			Qt::AlignVCenter | Qt::AlignLeft | Qt::TextWordWrap,
			_list->empty);
	}
	p.restore();

	if (const auto max = maxScroll(); max > 0.) {
		const auto bar = std::max(area.height() * area.height() / _contentHeight, px(32));
		p.setPen(Qt::NoPen);
		p.setBrush(QColor(c.note.red(), c.note.green(), c.note.blue(), 120));
		p.drawRoundedRect(
			QRectF(
				card.right() - px(8),
				area.y() + (area.height() - bar) * _scroll / max,
				px(4),
				bar),
			px(2),
			px(2));
	}
}

void Page::paintSnow(QPainter &p, const QRectF &rect) {
	const auto time = _clock.elapsed() / 1000.;
	p.setPen(Qt::NoPen);
	const auto opacity = p.opacity();
	for (auto i = 0; i != kFlakes + kCrystals; ++i) {
		// The large ones are near, so they fall faster.
		const auto crystal = (i >= kFlakes);
		const auto closeness = crystal ? 1. : Chance(i, 1);
		const auto size = px(crystal ? (12. + 10. * Chance(i, 1)) : (2. + 4. * closeness));
		const auto speed = px(crystal ? 34. : (14. + 22. * closeness));
		const auto high = rect.height() + 2 * size;
		const auto y = std::fmod(Chance(i, 2) * high + time * speed, high) - size;
		const auto sway = std::sin(time * (0.4 + Chance(i, 3) * 0.6) + i) * px(14);
		const auto x = Chance(i, 4) * rect.width() + sway;
		p.setOpacity(opacity * (crystal ? 0.9 : (0.4 + 0.5 * Chance(i, 5))));
		const auto place = QRectF(rect.x() + x, rect.y() + y, size, size);
		if (crystal) {
			const auto side = _crystals.height();
			p.drawPixmap(
				place,
				_crystals,
				QRectF((i % (_crystals.width() / side)) * side, 0., side, side));
		} else {
			p.setBrush(Qt::white);
			p.drawEllipse(place);
		}
	}
	p.setOpacity(opacity);
}

void Page::paintSection(QPainter &p, int section) {
	const auto rect = sectionRect(section);
	const auto open = openness(section);
	const auto isOpen = (section == _open);
	const auto &from = _sections[section];
	p.save();
	p.setClipRect(rect, Qt::IntersectClip);

	const auto &picture = photo(section);
	const auto full = QSizeF(picture.size()) / picture.devicePixelRatio();
	p.drawPixmap(
		QPointF(
			rect.x() - std::max(full.width() - rect.width(), 0.) * from.focus.x(),
			rect.y() - std::max(full.height() - rect.height(), 0.) * from.focus.y()),
		picture);

	// White words stand on the photo, so it is darker where they are.
	const auto shade = [&](QRectF where, int above, int below) {
		auto gradient = QLinearGradient(where.topLeft(), where.bottomLeft());
		gradient.setColorAt(0., QColor(6, 14, 28, above));
		gradient.setColorAt(1., QColor(6, 14, 28, below));
		p.fillRect(where, gradient);
	};
	if (open > 0.) {
		p.setOpacity(open);
		shade(QRectF(rect.x(), rect.y(), rect.width(), px(wide() ? 260 : 120)), from.shade, 0);
	}
	if (open < 1.) {
		p.setOpacity(1. - open);
		if (wide()) {
			const auto high = rect.height() * 0.45;
			shade(QRectF(rect.x(), rect.bottom() - high, rect.width(), high), 0, 200);
		} else {
			p.fillRect(rect, QColor(6, 14, 28, 120));
		}
	}

	const auto spot = Spot{ Spot::Type::Section, section };
	if (!isOpen && (_over == spot || _pressed == spot)) {
		p.setOpacity(1.);
		p.fillRect(rect, QColor(255, 255, 255, 28));
	}
	if (open < 1.) {
		p.setOpacity(1. - std::min(open * 3., 1.));
		p.setPen(Qt::white);
		const auto summary = from.summary ? from.summary() : QString();
		const auto left = rect.x() + px(wide() ? 14 : 20);
		const auto width = rect.right() - left - px(8);
		const auto name = QFontMetricsF(font(wide() ? 16 : 15, true));
		p.setFont(font(wide() ? 16 : 15, true));
		if (wide()) {
			p.drawText(
				QRectF(left, rect.bottom() - px(80), width, px(24)),
				Qt::AlignVCenter | Qt::AlignLeft,
				name.elidedText(from.title, Qt::ElideRight, width));
			p.setFont(font(13));
			p.drawText(
				QRectF(left, rect.bottom() - px(56), width, px(40)),
				Qt::AlignTop | Qt::AlignLeft | Qt::TextWordWrap,
				summary);
		} else {
			p.drawText(
				QRectF(left, rect.y(), width, rect.height()),
				Qt::AlignVCenter | Qt::AlignLeft,
				from.title);
			p.setFont(font(13));
			p.drawText(
				QRectF(left, rect.y(), rect.right() - px(20) - left, rect.height()),
				Qt::AlignVCenter | Qt::AlignRight,
				summary);
		}
	}
	if (!isOpen) {
		p.setOpacity(1.);
		if (_keyboard && _focused == spot) {
			paintFocus(p, rect.adjusted(px(2), px(2), -px(2), -px(2)), px(4));
		}
		// The line between two photos.
		const auto line = std::max(std::round(px(2)), 1.);
		p.fillRect(wide()
			? QRectF((section < _open) ? (rect.right() - line) : rect.x(), rect.y(), line, rect.height())
			: QRectF(rect.x(), (section < _open) ? (rect.bottom() - line) : rect.y(), rect.width(), line),
			colors().back);
		p.restore();
		return;
	}

	const auto shown = std::clamp((_moved - 0.35) / 0.65, 0., 1.);
	p.setOpacity(shown);
	if (!_look.calm) {
		paintSnow(p, rect);
	}
	const auto large = px(wide() ? 44 : 26);
	p.setFont(font(wide() ? 44 : 26, true));
	p.setPen(Qt::white);
	p.drawText(
		QRectF(
			rect.x() + px(wide() ? 32 : 20),
			rect.y() + px(wide() ? 80 : 10),
			openSize().width() - px(40),
			large * 1.4),
		Qt::AlignVCenter | Qt::AlignLeft,
		from.title);
	paintCard(p, shown);
	_pet.paint(p, edge(), _look.calm ? 0. : (_clock.elapsed() / 1000.));
	p.restore();
}

void Page::paintEvent(QPaintEvent *e) {
	auto p = QPainter(this);
	p.setRenderHint(QPainter::Antialiasing);
	p.setRenderHint(QPainter::TextAntialiasing);
	p.setClipRect(e->rect());
	if (const auto header = headerHeight(); header > 0.) {
		const auto c = colors();
		p.fillRect(QRectF(0., 0., width(), header), c.card);
		p.setFont(font(17, true));
		p.setPen(c.text);
		p.drawText(
			QRectF(px(56), 0., width() - px(64), header),
			Qt::AlignVCenter | Qt::AlignLeft,
			QStringLiteral("PingoGram"));
	}
	for (auto i = 0; i != int(_sections.size()); ++i) {
		if (sectionRect(i).toAlignedRect().intersects(e->rect())) {
			paintSection(p, i);
		}
	}
	const auto rect = closeRect();
	const auto c = colors();
	const auto over = (_over.type == Spot::Type::Close);
	p.setOpacity(1.);
	if (wide() || over) {
		p.setPen(Qt::NoPen);
		p.setBrush(!_look.dark
			? (over ? c.over : c.card)
			: over
			? QColor(0x38, 0x4e, 0x78)
			: wide()
			? QColor(0x2c, 0x3f, 0x63)
			: c.over);
		p.drawEllipse(rect);
	}
	p.setPen(c.text);
	paintBackArrow(p, rect.center(), px(16));
	if (_keyboard && _focused.type == Spot::Type::Close) {
		paintFocus(p, rect, rect.width() / 2.);
	}
}

} // namespace PingoGram
