// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_news.h"

#include <QtGui/QKeyEvent>
#include <QtGui/QPainter>
#include <QtGui/QPainterPath>
#include <QtWidgets/QAbstractButton>
#include <QtWidgets/QLabel>
#include <QtWidgets/QScrollArea>
#include <QtWidgets/QScrollBar>

#include <algorithm>
#include <cmath>
#include <utility>

namespace PingoGram {
namespace {

constexpr auto kWide = 720.;
constexpr auto kHigh = 460.;
constexpr auto kNarrow = 400.;
constexpr auto kSceneWide = 264.;
constexpr auto kSceneHigh = 148.;
constexpr auto kPad = 24.;
constexpr auto kButton = 44.;
constexpr auto kRadius = 12.;
// Where the open snow begins in the photo, from its top.
constexpr auto kHorizon = 0.695;

struct Colors {
	QColor back;
	QColor strong;
	QColor soft;
	QColor accent;
	QColor quiet; // Of the button that does nothing.
	QColor button;
};

[[nodiscard]] Colors ColorsFor(bool dark) {
	return dark ? Colors{
		.back = QColor(0x16, 0x22, 0x38),
		.strong = QColor(0xff, 0xff, 0xff),
		.soft = QColor(0xb4, 0xc1, 0xd6),
		.accent = QColor(0x7d, 0xb8, 0xff),
		.quiet = QColor(0x27, 0x37, 0x54),
		.button = QColor(0x00, 0x68, 0xcf),
	} : Colors{
		.back = QColor(0xff, 0xff, 0xff),
		.strong = QColor(0x0b, 0x14, 0x20),
		.soft = QColor(0x4d, 0x58, 0x66),
		.accent = QColor(0x00, 0x62, 0xc4),
		.quiet = QColor(0xe9, 0xee, 0xf4),
		.button = QColor(0x00, 0x68, 0xcf),
	};
}

[[nodiscard]] QFont Sized(QFont font, double size) {
	font.setPixelSize(std::max(int(std::lround(size)), 1));
	return font;
}

} // namespace

class News::Button final : public QAbstractButton {
public:
	Button(QWidget *parent, const PageLook &look, bool main)
	: QAbstractButton(parent)
	, _colors(ColorsFor(look.dark))
	, _main(main)
	, _scale(look.scale) {
		setFont(Sized(look.semibold, 15 * _scale));
		setCursor(Qt::PointingHandCursor);
		setFocusPolicy(Qt::StrongFocus);
		setAttribute(Qt::WA_Hover);
	}

	QSize sizeHint() const override {
		const auto wide = QFontMetricsF(font()).horizontalAdvance(text());
		return QSize(
			int(std::ceil(wide + 40 * _scale)),
			int(std::lround(kButton * _scale)));
	}

protected:
	void paintEvent(QPaintEvent *e) override {
		auto p = QPainter(this);
		p.setRenderHint(QPainter::Antialiasing);
		const auto radius = 8 * _scale;
		auto fill = _main ? _colors.button : _colors.quiet;
		if (isDown()) {
			fill = fill.darker(118);
		} else if (underMouse()) {
			fill = fill.darker(108);
		}
		p.setPen(Qt::NoPen);
		p.setBrush(fill);
		p.drawRoundedRect(rect(), radius, radius);
		if (hasFocus()) {
			const auto line = 2 * _scale;
			p.setBrush(Qt::NoBrush);
			p.setPen(QPen(_main ? QColor(255, 255, 255) : _colors.accent, line));
			p.drawRoundedRect(
				QRectF(rect()).adjusted(1.5 * line, 1.5 * line, -1.5 * line, -1.5 * line),
				radius - line,
				radius - line);
		}
		p.setPen(_main ? QColor(255, 255, 255) : _colors.strong);
		p.setFont(font());
		p.drawText(rect(), Qt::AlignCenter, text());
	}

private:
	const Colors _colors;
	const bool _main = false;
	const double _scale = 1.;

};

// Everything that is new, one line under another. Laid out for a width once, so scrolling only moves it.
class News::Lines final : public QWidget {
public:
	Lines(const PageLook &look, const NewsText &text)
	: _colors(ColorsFor(look.dark))
	, _scale(look.scale) {
		const auto regular = Sized(look.regular, 14 * _scale);
		const auto semibold = Sized(look.semibold, 14 * _scale);
		const auto head = Sized(look.semibold, 16 * _scale);
		auto spoken = QStringList();
		const auto add = [&](const QString &text, const QFont &font, bool strong, double gap, bool dot = false) {
			if (!text.isEmpty()) {
				_lines.push_back({ text, font, strong, dot, _lines.empty() ? 0. : gap });
				spoken.push_back(text);
			}
		};
		if (!text.added.empty()) {
			add(QStringLiteral("Добавилось"), head, true, 0.);
			for (const auto &added : text.added) {
				add(added.title, semibold, true, 10.);
				add(added.text, regular, false, 1.);
			}
		}
		if (!text.fixed.empty()) {
			add(QStringLiteral("Исправлено"), head, true, 22.);
			for (const auto &fixed : text.fixed) {
				add(fixed.about, semibold, true, 10.);
				for (const auto &what : fixed.what) {
					add(what, regular, false, 3., true);
				}
			}
		}
		if (_lines.empty()) {
			add(QStringLiteral("Чаты и настройки останутся на месте."), regular, false, 0.);
		}
		setAccessibleName(spoken.join(QStringLiteral(". ")));
		setAttribute(Qt::WA_OpaquePaintEvent);
	}

	int layOut(int width) {
		auto y = 0.;
		for (auto &line : _lines) {
			const auto left = line.dot ? (14 * _scale) : 0.;
			y += line.gap * _scale;
			const auto high = QFontMetricsF(line.font).boundingRect(
				QRectF(0, 0, width - left, 100000),
				Qt::TextWordWrap,
				line.text).height();
			line.rect = QRectF(left, y, width - left, std::ceil(high));
			y += line.rect.height();
		}
		const auto result = int(std::ceil(y));
		resize(width, result);
		return result;
	}

protected:
	void paintEvent(QPaintEvent *e) override {
		auto p = QPainter(this);
		p.setRenderHint(QPainter::Antialiasing);
		p.fillRect(e->rect(), _colors.back);
		for (const auto &line : _lines) {
			if (!line.rect.adjusted(-20 * _scale, 0, 0, 0).intersects(e->rect())) {
				continue;
			}
			if (line.dot) {
				const auto middle = QFontMetricsF(line.font).height() / 2.;
				p.setPen(Qt::NoPen);
				p.setBrush(_colors.accent);
				p.drawEllipse(QPointF(3 * _scale, line.rect.y() + middle), 2 * _scale, 2 * _scale);
			}
			p.setFont(line.font);
			p.setPen(line.strong ? _colors.strong : _colors.soft);
			p.drawText(line.rect, Qt::TextWordWrap, line.text);
		}
	}

private:
	struct Line {
		QString text;
		QFont font;
		bool strong = false;
		bool dot = false;
		double gap = 0.;
		QRectF rect;
	};

	const Colors _colors;
	const double _scale = 1.;
	std::vector<Line> _lines;

};

News::News(QWidget *parent, PageLook look, const NewsText &text)
: QWidget(parent)
, _look(std::move(look))
, _scroll(new QScrollArea(this))
, _lines(new Lines(_look, text))
, _words(new QLabel(this))
, _later(new Button(this, _look, false))
, _agree(new Button(this, _look, true)) {
	const auto colors = ColorsFor(_look.dark);
	setAccessibleName(QStringLiteral("У меня новое обновление"));
	setFocusPolicy(Qt::StrongFocus);

	_scroll->setFrameShape(QFrame::NoFrame);
	_scroll->setHorizontalScrollBarPolicy(Qt::ScrollBarAlwaysOff);
	_scroll->setFocusPolicy(Qt::NoFocus);
	_scroll->setWidget(_lines);
	_scroll->verticalScrollBar()->setSingleStep(int(std::lround(px(22))));
	_scroll->setStyleSheet(QStringLiteral(
		"QScrollArea, QScrollArea > QWidget { background: %1; border: none; }"
		"QScrollBar:vertical { background: %1; width: %2px; margin: 0; border: none; }"
		"QScrollBar::handle:vertical { background: %3; border-radius: %4px; min-height: %5px; }"
		"QScrollBar::add-line, QScrollBar::sub-line { height: 0; border: none; }"
		"QScrollBar::add-page, QScrollBar::sub-page { background: %1; }"
	).arg(
		colors.back.name(),
		QString::number(std::lround(px(6))),
		_look.dark ? QStringLiteral("#46597c") : QStringLiteral("#bcc7d4"),
		QString::number(std::lround(px(6)) / 2),
		QString::number(std::lround(px(36)))));

	_words->setFont(Sized(_look.regular, px(13)));
	_words->setWordWrap(true);
	_words->setAlignment(Qt::AlignLeft | Qt::AlignVCenter);
	_words->setStyleSheet(QStringLiteral("QLabel { background: transparent; color: %1; }").arg(colors.strong.name()));

	connect(_later, &QAbstractButton::clicked, this, [=, this] {
		if (closed) {
			closed();
		}
	});
	connect(_agree, &QAbstractButton::clicked, this, [=, this] {
		if (agreed) {
			agreed();
		}
	});
	_clock.start();
	connect(&_timer, &QTimer::timeout, this, [=, this] {
		const auto now = _pet.bounds(edge(), _clock.elapsed() / 1000.).toAlignedRect();
		update(now.united(std::exchange(_drawn, now)));
		updateTimer();
	});
	setStage(Stage::Offered);
}

double News::px(double value) const {
	return value * _look.scale;
}

bool News::wide() const {
	return width() > px(kNarrow);
}

QSize News::wanted(QSize window) const {
	const auto margin = px(16);
	const auto wide = (window.width() >= px(kWide) + 2 * margin);
	return QSizeF(
		std::min(px(wide ? kWide : kNarrow), window.width() - 2 * margin),
		std::min(px(wide ? kHigh : 560.), window.height() - 2 * margin)
	).toSize();
}

QRectF News::sceneRect() const {
	return wide()
		? QRectF(0, 0, std::round(px(kSceneWide)), height())
		// A low window leaves more of itself to the words.
		: QRectF(0, 0, width(), std::round(px(height() < px(440) ? 84. : kSceneHigh)));
}

QRectF News::barRect() const {
	const auto left = (wide() ? sceneRect().width() : 0.) + px(kPad);
	const auto pad = px(wide() ? kPad : 16.);
	const auto start = wide() ? left : pad;
	return QRectF(
		start,
		height() - pad - px(kButton) - px(16),
		width() - pad - start,
		px(4));
}

Pet::Edge News::edge() const {
	const auto scene = sceneRect();
	return {
		.left = scene.x(),
		.top = scene.bottom() - px(wide() ? 96. : 22.),
		.width = scene.width(),
		.scale = px(wide() ? 2.4 : 2.),
		.snow = 0.,
		.throws = false,
	};
}

void News::setStage(Stage stage, double done, const QString &words) {
	const auto changed = (_stage != stage) || _agree->text().isEmpty();
	_stage = stage;
	_done = std::clamp(done, 0., 1.);
	const auto busy = (stage == Stage::Loading) || (stage == Stage::Placing);
	if (changed) {
		const auto held = _agree->hasFocus();
		_later->setText(busy
			? QStringLiteral("Свернуть")
			: (stage == Stage::Ready)
			? QStringLiteral("Потом")
			: (stage == Stage::Failed)
			? QStringLiteral("Закрыть")
			: QStringLiteral("Позже"));
		_agree->setText((stage == Stage::Ready)
			? QStringLiteral("Перезапустить")
			: (stage == Stage::Failed)
			? QStringLiteral("Повторить")
			: QStringLiteral("Обновить"));
		_agree->setVisible(!busy);
		if (busy && held) {
			_later->setFocus();
		}
	}
	if (_words->text() != words) {
		_words->setText(words);
	}
	if (changed) {
		_words->setVisible(stage != Stage::Offered);
		resizeEvent(nullptr);
		update();
	} else {
		update(barRect().toAlignedRect().adjusted(-1, -1, 1, 1));
	}
}

void News::resizeEvent(QResizeEvent *e) {
	if (width() <= 0 || height() <= 0) {
		return;
	}
	const auto pad = px(wide() ? kPad : 16.);
	const auto left = std::round((wide() ? sceneRect().width() : 0.) + pad);
	const auto right = width() - pad;
	const auto bottom = height() - pad;
	const auto high = std::lround(px(kButton));
	const auto place = [&](QWidget *widget, double x, double y, double width, double height) {
		widget->setGeometry(QRectF(x, y, width, height).toRect());
	};
	const auto busy = (_stage == Stage::Loading) || (_stage == Stage::Placing);
	if (wide()) {
		const auto agree = _agree->sizeHint().width();
		const auto later = _later->sizeHint().width();
		place(_agree, right - agree, bottom - high, agree, high);
		place(_later, (busy ? right : (right - agree - px(8))) - later, bottom - high, later, high);
	} else {
		const auto later = busy
			? (right - left)
			: std::max(double(_later->sizeHint().width()), std::floor((right - left) * 0.36));
		place(_later, left, bottom - high, later, high);
		place(_agree, left + later + px(8), bottom - high, right - left - later - px(8), high);
	}
	auto till = bottom - high - px(16);
	if (_stage != Stage::Offered) {
		const auto lines = std::max(
			_words->heightForWidth(int(right - left)),
			int(std::lround(px(18))));
		if (busy) {
			till = barRect().top() - px(6);
		}
		place(_words, left, till - lines, right - left, lines);
		till -= lines + px(12);
	}
	const auto top = (wide() ? 0. : sceneRect().bottom()) + px(wide() ? 24. : 14.) + px(28) + px(wide() ? 14. : 10.);
	const auto bar = std::lround(px(6));
	// The bar stands in the margin, so the words keep the same edge as the buttons.
	place(_scroll, left, top, right - left + bar + px(4), std::max(till - top, 1.));
	_lines->layOut(int(std::lround(right - left)));

	const auto scene = sceneRect();
	const auto ratio = devicePixelRatioF();
	const auto size = (scene.size() * ratio).toSize();
	if (_photo.size() != size) {
		const auto photo = Picture(_look.dark ? "pingo-winter-dark.jpg" : "pingo-winter-light.jpg");
		// Moved so that its open snow is where he walks.
		const auto feet = edge().top - px(10);
		const auto scale = std::max({
			size.width() / double(photo.width()),
			feet * ratio / (photo.height() * kHorizon),
			(scene.height() - feet) * ratio / (photo.height() * (1. - kHorizon)),
		});
		_photo = QPixmap(size);
		auto p = QPainter(&_photo);
		p.setRenderHint(QPainter::SmoothPixmapTransform);
		p.drawPixmap(
			QRectF(
				(size.width() - photo.width() * scale) / 2.,
				feet * ratio - photo.height() * scale * kHorizon,
				photo.width() * scale,
				photo.height() * scale),
			photo,
			QRectF(photo.rect()));
		p.end();
		_photo.setDevicePixelRatio(ratio);
	}
}

void News::paintEvent(QPaintEvent *e) {
	auto p = QPainter(this);
	p.setRenderHint(QPainter::Antialiasing);
	const auto colors = ColorsFor(_look.dark);
	const auto radius = px(kRadius);
	auto shape = QPainterPath();
	shape.addRoundedRect(rect(), radius, radius);
	p.fillPath(shape, colors.back);

	const auto scene = sceneRect();
	if (scene.intersects(e->rect())) {
		auto cut = QPainterPath();
		cut.addRect(scene);
		p.save();
		p.setClipPath(shape.intersected(cut));
		p.drawPixmap(scene.topLeft(), _photo);
		_pet.paint(p, edge(), _look.calm ? 0. : (_clock.elapsed() / 1000.));
		p.restore();
	}

	const auto left = wide() ? (scene.width() + px(kPad)) : px(16);
	p.setFont(Sized(_look.semibold, px(20)));
	p.setPen(colors.strong);
	p.drawText(
		QRectF(
			left,
			(wide() ? 0. : scene.bottom()) + px(wide() ? 24. : 14.),
			width() - left - px(16),
			px(28)),
		Qt::AlignLeft | Qt::AlignVCenter,
		(_stage == Stage::Ready)
			? QStringLiteral("Обновление готово")
			: QStringLiteral("У меня новое обновление"));

	if (_stage == Stage::Loading || _stage == Stage::Placing) {
		const auto bar = barRect();
		const auto round = bar.height() / 2.;
		p.setPen(Qt::NoPen);
		p.setBrush(colors.quiet);
		p.drawRoundedRect(bar, round, round);
		p.setBrush(colors.accent);
		p.drawRoundedRect(
			QRectF(bar.x(), bar.y(), std::max(bar.width() * _done, bar.height()), bar.height()),
			round,
			round);
	}
}

void News::keyPressEvent(QKeyEvent *e) {
	const auto bar = _scroll->verticalScrollBar();
	const auto key = e->key();
	if (key == Qt::Key_Return || key == Qt::Key_Enter) {
		(_later->hasFocus() || !_agree->isVisible() ? _later : _agree)->click();
	} else if (key == Qt::Key_Escape) {
		_later->click();
	} else if (key == Qt::Key_Down || key == Qt::Key_Up) {
		bar->setValue(bar->value() + bar->singleStep() * (key == Qt::Key_Down ? 1 : -1));
	} else if (key == Qt::Key_PageDown || key == Qt::Key_PageUp) {
		bar->setValue(bar->value() + bar->pageStep() * (key == Qt::Key_PageDown ? 1 : -1));
	} else {
		QWidget::keyPressEvent(e);
	}
}

bool News::event(QEvent *e) {
	const auto type = e->type();
	if (type == QEvent::Show
		|| type == QEvent::Hide
		|| type == QEvent::WindowActivate
		|| type == QEvent::WindowDeactivate) {
		updateTimer();
	}
	return QWidget::event(e);
}

void News::updateTimer() {
	const auto goes = !_look.calm && isVisible() && isActiveWindow();
	if (goes && !_timer.isActive()) {
		_timer.start(33);
	} else if (!goes) {
		_timer.stop();
	}
}

} // namespace PingoGram
