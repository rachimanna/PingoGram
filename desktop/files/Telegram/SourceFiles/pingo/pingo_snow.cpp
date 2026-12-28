// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_snow.h"

#include "pingo/pingo_pet.h"

#include <QtCore/QRandomGenerator>
#include <QtGui/QPainter>
#include <QtGui/QRadialGradient>

#include <algorithm>
#include <cmath>

namespace PingoGram {
namespace {

constexpr auto kMost = 42;
constexpr auto kLeast = 14;
// One flake for this much of the chat, in phone points.
constexpr auto kRoom = 13000.;
constexpr auto kPi = 3.14159265358979;
// The fall is this long on a phone. In a higher window it takes as much longer, so the pace stays.
constexpr auto kFall = 760.;

[[nodiscard]] double Between(double from, double till) {
	return from + (till - from) * QRandomGenerator::global()->generateDouble();
}

// The same number for the same flake every time, 0 to 1.
[[nodiscard]] double Chance(int which, int what) {
	const auto value = std::sin(which * 127.1 + what * 311.7) * 43758.5453;
	return value - std::floor(value);
}

} // namespace

void PaintSnowfall(
		QPainter &p,
		const QRectF &rect,
		const QPixmap &crystals,
		double scale,
		double time) {
	constexpr auto kPowder = 52;
	constexpr auto kCrystals = 10;
	p.save();
	p.setClipRect(rect, Qt::IntersectClip);
	p.setPen(Qt::NoPen);
	const auto opacity = p.opacity();
	for (auto i = 0; i != kPowder + kCrystals; ++i) {
		// The large ones are near, so they fall faster.
		const auto crystal = (i >= kPowder);
		const auto closeness = crystal ? 1. : Chance(i, 1);
		const auto size = scale * (crystal
			? (12. + 10. * Chance(i, 1))
			: (2. + 4. * closeness));
		const auto speed = scale * (crystal ? 34. : (14. + 22. * closeness));
		const auto high = rect.height() + 2 * size;
		const auto y = std::fmod(Chance(i, 2) * high + time * speed, high) - size;
		const auto sway = std::sin(time * (0.4 + Chance(i, 3) * 0.6) + i) * scale * 14.;
		const auto x = Chance(i, 4) * rect.width() + sway;
		p.setOpacity(opacity * (crystal ? 0.9 : (0.4 + 0.5 * Chance(i, 5))));
		const auto place = QRectF(rect.x() + x, rect.y() + y, size, size);
		if (crystal) {
			const auto side = crystals.height();
			p.drawPixmap(
				place,
				crystals,
				QRectF((i % (crystals.width() / side)) * side, 0., side, side));
		} else {
			p.setBrush(Qt::white);
			p.drawEllipse(place);
		}
	}
	p.restore();
}

Flakes::Flakes() {
	_flakes.reserve(kMost);
	for (auto i = 0; i != kMost; ++i) {
		const auto close = (i % 7 == 0);
		const auto crystal = !close && (i % 3 == 0);
		_flakes.push_back({
			.picture = crystal ? (i / 3 % 6) : -1,
			.size = close
				? Between(9., 14.)
				: crystal
				? Between(8., 12.)
				: Between(3.5, 6.5),
			.light = close ? 0.55 : crystal ? 0.85 : 0.8,
			.x = std::fmod(i * 0.618, 1.),
			.sway = Between(7., 18.),
			.shift = Between(0., 2. * kPi),
			.angle = Between(0., 360.),
			.spin = Between(90., 240.) * ((i % 2) ? 1. : -1.),
			.seconds = close
				? Between(9., 12.)
				: crystal
				? Between(12., 17.)
				: Between(16., 24.),
			.phase = Between(0., 1.),
			.turns = 1 + i % 2,
		});
	}
}

void Flakes::setDark(bool dark) {
	if (_dark == (dark ? 1 : 0)) {
		return;
	}
	_dark = dark ? 1 : 0;
	const auto white = dark ? QColor(255, 255, 255) : QColor(0x4f, 0x86, 0xaa);
	_powder = QPixmap(32, 32);
	_powder.fill(Qt::transparent);
	{
		auto p = QPainter(&_powder);
		auto soft = QRadialGradient(16., 16., 16.);
		auto color = white;
		soft.setColorAt(0., color);
		color.setAlphaF(0.7f);
		soft.setColorAt(0.45, color);
		color.setAlphaF(0.f);
		soft.setColorAt(1., color);
		p.fillRect(_powder.rect(), soft);
	}
	const auto sheet = Picture("pingo-snow.png");
	const auto side = sheet.height();
	for (auto i = 0; i != int(_crystals.size()); ++i) {
		_crystals[i] = sheet.copy(i * side, 0, side, side);
		if (!dark && !_crystals[i].isNull()) {
			// The crystal's own light and shade, turned blue.
			auto p = QPainter(&_crystals[i]);
			p.setCompositionMode(QPainter::CompositionMode_SourceAtop);
			auto tint = white;
			tint.setAlphaF(0.75f);
			p.fillRect(_crystals[i].rect(), tint);
		}
	}
}

int Flakes::Count(const QRectF &area, double scale) {
	const auto room = area.width() * area.height() / (scale * scale);
	return std::clamp(int(room / kRoom), kLeast, kMost);
}

QRectF Flakes::Place(
		const Flake &flake,
		const QRectF &area,
		double scale,
		double time) {
	const auto high = area.height() / scale + 40.;
	const auto u = std::fmod(
		time / (flake.seconds * high / kFall) + flake.phase,
		1.);
	const auto x = area.x()
		+ flake.x * area.width()
		+ std::sin(u * 2. * kPi * flake.turns + flake.shift)
			* flake.sway
			* scale;
	const auto y = area.y() + (u * high - 20.) * scale;
	const auto size = flake.size * scale;
	return QRectF(x - size / 2., y - size / 2., size, size);
}

void Flakes::paint(
		QPainter &p,
		const QRectF &area,
		double scale,
		double time,
		const QRect &clip) {
	const auto count = Count(area, scale);
	const auto opacity = p.opacity();
	const auto smooth = p.testRenderHint(QPainter::SmoothPixmapTransform);
	p.setRenderHint(QPainter::SmoothPixmapTransform);
	for (auto i = 0; i != count; ++i) {
		const auto &flake = _flakes[i];
		const auto rect = Place(flake, area, scale, time);
		const auto around = rect.width() / 4.;
		if (!rect.adjusted(-around, -around, around, around).intersects(clip)) {
			continue;
		}
		p.setOpacity(opacity * flake.light);
		if (flake.picture < 0) {
			p.drawPixmap(rect, _powder, QRectF(_powder.rect()));
			continue;
		}
		const auto &picture = _crystals[flake.picture];
		const auto was = p.transform();
		p.translate(rect.center());
		p.rotate(flake.angle + flake.spin * std::fmod(
			time / flake.seconds,
			360.));
		p.drawPixmap(
			QRectF(
				-rect.width() / 2.,
				-rect.height() / 2.,
				rect.width(),
				rect.height()),
			picture,
			QRectF(picture.rect()));
		p.setTransform(was);
	}
	p.setOpacity(opacity);
	p.setRenderHint(QPainter::SmoothPixmapTransform, smooth);
}

QRegion Flakes::region(
		const QRectF &area,
		double scale,
		double time) const {
	auto result = QRegion();
	const auto count = Count(area, scale);
	const auto within = area.toAlignedRect();
	for (auto i = 0; i != count; ++i) {
		const auto rect = Place(_flakes[i], area, scale, time);
		// The corners of a turned crystal reach farther than it does.
		const auto around = rect.width() / 4. + 1.;
		result += rect.adjusted(
			-around,
			-around,
			around,
			around).toAlignedRect().intersected(within);
	}
	return result;
}

} // namespace PingoGram
