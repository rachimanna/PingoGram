// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_welcome.h"

#include "pingo/pingo_snow.h"

#include <QtCore/QEvent>
#include <QtGui/QLinearGradient>
#include <QtGui/QPainter>
#include <QtGui/QPainterPath>
#include <QtGui/QPaintEvent>

#include <algorithm>
#include <cmath>
#include <utility>

namespace PingoGram {
namespace {

constexpr auto kMiddle = 2;
constexpr auto kChangeTime = 240.;
constexpr auto kCardWidth = 460.;
constexpr auto kCardAbove = 76.; // From the top of the card to the contents.
constexpr auto kCardHeight = 572.;
constexpr auto kMiddleWidth = 520.; // At least.
constexpr auto kStripWidth = 64.; // At least.

} // namespace

Welcome::Welcome(QWidget *parent, PageLook look, QColor card)
: QWidget(parent)
, _look(std::move(look))
, _card(card)
, _crystals(Picture("pingo-snow.png"))
, _logo(Picture("pingo-logo.png"))
, _strips{
	Strip{ "pingo-nature-3.jpg", { 0.5, 0.6 } },
	Strip{ "pingo-nature-1.jpg", { 0.42, 0.8 } },
	Strip{ _look.dark ? "pingo-winter-dark.jpg" : "pingo-winter-light.jpg", { 0.5, 0.4 } },
	Strip{ "pingo-nature-2.jpg", { 0.34, 0.45 } },
	Strip{ "pingo-nature-4.jpg", { 0.5, 0.5 } },
} {
	setAttribute(Qt::WA_TransparentForMouseEvents);
	setAttribute(Qt::WA_OpaquePaintEvent);
	setFocusPolicy(Qt::NoFocus);
	_clock.start();
	connect(&_timer, &QTimer::timeout, this, [=, this] { tick(); });
}

double Welcome::px(double value) const {
	return value * _look.scale;
}

QFont Welcome::font(double size, bool semibold) const {
	auto result = semibold ? _look.semibold : _look.regular;
	result.setPixelSize(std::max(int(std::lround(px(size))), 1));
	return result;
}

void Welcome::setLook(PageLook look, QColor card) {
	_look = std::move(look);
	_card = card;
	_strips[kMiddle].photo = _look.dark
		? "pingo-winter-dark.jpg"
		: "pingo-winter-light.jpg";
	for (auto &strip : _strips) {
		strip.ready = QPixmap();
	}
	layoutStrips();
	updateTimer();
	update();
}

void Welcome::setPlaces(int top, QRect button) {
	if (_top != top || _button != button) {
		_top = top;
		_button = button;
		update();
	}
}

void Welcome::setNamed(bool named, bool animated) {
	_named = named;
	if (!animated || _look.calm) {
		_shown = named ? 1. : 0.;
	}
	updateTimer();
	update();
}

QRect Welcome::card() const {
	const auto wide = int(std::lround(px(kCardWidth)));
	const auto high = int(std::lround(px(kCardHeight)));
	const auto margin = int(std::lround(px(24)));
	if (width() < wide + 2 * margin) {
		return rect();
	}
	const auto left = (width() - wide) / 2;
	return (height() < high + 2 * margin)
		? QRect(left, 0, wide, height())
		: QRect(left, _top - int(std::lround(px(kCardAbove))), wide, high);
}

Pet::Edge Welcome::edge() const {
	const auto on = _named ? _button : card();
	const auto aside = _named ? 0. : px(14);
	return {
		.left = on.x() + aside,
		.top = on.y() + (_named ? 0. : px(1)),
		.width = on.width() - 2 * aside,
		.scale = px(_named ? 1.1 : 1.3),
		.snow = _named ? 0. : px(1),
		.throws = !_named,
	};
}

void Welcome::layoutStrips() {
	const auto least = px(kStripWidth);
	const auto room = width() - px(kMiddleWidth);
	const auto aside = (room >= 4 * least) ? 2 : (room >= 2 * least) ? 1 : 0;
	const auto middle = aside
		? std::max(px(kMiddleWidth), width() * 0.44)
		: double(width());
	const auto strip = aside ? ((width() - middle) / (2 * aside)) : 0.;
	auto from = 0.;
	for (auto i = 0; i != int(_strips.size()); ++i) {
		const auto size = (i == kMiddle)
			? middle
			: (std::abs(i - kMiddle) <= aside)
			? strip
			: 0.;
		const auto left = int(std::lround(from));
		from += size;
		const auto rect = QRect(left, 0, int(std::lround(from)) - left, height());
		if (_strips[i].rect.size() != rect.size()) {
			_strips[i].ready = QPixmap();
		}
		_strips[i].rect = rect;
	}
}

void Welcome::prepare(Strip &strip) {
	const auto ratio = devicePixelRatioF();
	const auto size = (QSizeF(strip.rect.size()) * ratio).toSize();
	if (strip.ready.size() == size || size.isEmpty()) {
		return;
	}
	const auto from = Picture(strip.photo);
	const auto scale = std::max(
		size.width() / double(from.width()),
		size.height() / double(from.height()));
	const auto seen = QSizeF(size) / scale;
	strip.ready = QPixmap(size);
	auto p = QPainter(&strip.ready);
	p.setRenderHint(QPainter::SmoothPixmapTransform);
	p.drawPixmap(
		QRectF(QPointF(), QSizeF(size)),
		from,
		QRectF(QPointF(
			(from.width() - seen.width()) * strip.focus.x(),
			(from.height() - seen.height()) * strip.focus.y()), seen));
	const auto middle = (&strip == &_strips[kMiddle]);
	if (!middle) {
		// The ones aside do not call for attention.
		p.fillRect(strip.ready.rect(), QColor(6, 14, 28, _look.dark ? 110 : 40));
	}
	p.end();
	strip.ready.setDevicePixelRatio(ratio);
}

void Welcome::paintSnow(QPainter &p) {
	PaintSnowfall(
		p,
		_strips[kMiddle].rect,
		_crystals,
		_look.scale,
		_clock.elapsed() / 1000.);
}

void Welcome::paintName(QPainter &p) {
	const auto middle = QRectF(_strips[kMiddle].rect);
	auto gradient = QLinearGradient(0., 0., 0., _top + px(250));
	gradient.setColorAt(0., QColor(6, 14, 28, 80));
	gradient.setColorAt(0.6, QColor(6, 14, 28, 125));
	gradient.setColorAt(0.8, QColor(6, 14, 28, 100));
	gradient.setColorAt(1., QColor(6, 14, 28, 0));
	p.fillRect(QRectF(middle.x(), 0., middle.width(), _top + px(250)), gradient);

	const auto side = px(96);
	const auto logo = QRectF(
		middle.center().x() - side / 2.,
		_top - px(16),
		side,
		side);
	auto path = QPainterPath();
	path.addRoundedRect(logo, px(24), px(24));
	p.save();
	p.setClipPath(path, Qt::IntersectClip);
	p.setRenderHint(QPainter::SmoothPixmapTransform);
	p.drawPixmap(logo, _logo, QRectF(_logo.rect()));
	p.restore();

	p.setPen(Qt::white);
	p.setFont(font(17, false));
	p.drawText(
		QRectF(middle.x(), _top + px(98), middle.width(), px(28)),
		Qt::AlignCenter,
		QStringLiteral("Добро пожаловать,"));
	p.setFont(font(40, true));
	p.drawText(
		QRectF(middle.x(), _top + px(126), middle.width(), px(58)),
		Qt::AlignCenter,
		QStringLiteral("я PingoGram"));
}

void Welcome::paintEvent(QPaintEvent *e) {
	auto p = QPainter(this);
	p.setRenderHint(QPainter::Antialiasing);
	p.setRenderHint(QPainter::TextAntialiasing);
	p.setClipRect(e->rect());
	for (auto &strip : _strips) {
		if (strip.rect.width() > 0 && strip.rect.intersects(e->rect())) {
			prepare(strip);
			p.drawPixmap(strip.rect.topLeft(), strip.ready);
		}
	}
	// The lines between the photos, as in the settings.
	const auto line = std::max(int(std::lround(px(2))), 1);
	for (auto i = 0; i != int(_strips.size()); ++i) {
		const auto &rect = _strips[i].rect;
		if (i != kMiddle && rect.width() > 0) {
			p.fillRect(
				(i < kMiddle) ? (rect.x() + rect.width() - line) : rect.x(),
				0,
				line,
				height(),
				QColor(0x0c, 0x14, 0x20));
		}
	}
	if (!_look.calm) {
		paintSnow(p);
	}
	if (_shown > 0.) {
		p.setOpacity(_shown);
		paintName(p);
	}
	if (_shown < 1.) {
		p.setOpacity(1. - _shown);
		const auto rect = card();
		if (rect.height() == height()) {
			p.fillRect(rect, _card);
		} else {
			p.setPen(Qt::NoPen);
			p.setBrush(_card);
			p.drawRoundedRect(rect, px(16), px(16));
		}
	}
	p.setOpacity(_named ? _shown : (1. - _shown));
	const auto on = edge();
	if (on.width > 0. && on.top >= Pet::Height(on) / 2.) {
		_pet.paint(p, on, _look.calm ? 0. : (_clock.elapsed() / 1000.));
	}
}

bool Welcome::event(QEvent *e) {
	const auto type = e->type();
	const auto result = QWidget::event(e);
	if (type == QEvent::Resize) {
		layoutStrips();
	} else if (type == QEvent::Show
		|| type == QEvent::Hide
		|| type == QEvent::WindowActivate
		|| type == QEvent::WindowDeactivate) {
		updateTimer();
	}
	return result;
}

void Welcome::updateTimer() {
	const auto quick = (_shown != (_named ? 1. : 0.));
	const auto slow = !_look.calm && isVisible() && isActiveWindow();
	if (!quick && !slow) {
		_timer.stop();
		return;
	}
	if (!_timer.isActive()) {
		_last = _clock.elapsed();
	}
	const auto interval = quick ? 15 : 33;
	if (!_timer.isActive() || _timer.interval() != interval) {
		_timer.start(interval);
	}
}

void Welcome::tick() {
	const auto now = _clock.elapsed();
	const auto passed = double(now - std::exchange(_last, now));
	const auto to = _named ? 1. : 0.;
	if (_shown != to) {
		const auto by = passed / kChangeTime;
		_shown = (to > _shown)
			? std::min(_shown + by, to)
			: std::max(_shown - by, to);
		update();
	} else {
		update(_strips[kMiddle].rect);
	}
	updateTimer();
}

} // namespace PingoGram
