// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_pet.h"

#include <QtCore/QString>
#include <QtGui/QPainter>

#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace PingoGram {
namespace {

enum class Move {
	Walk,
	Scoop,
	Rest,
};

struct Part {
	Move move;
	int steps;
	double end; // 0 is left, 1 is right.
	bool left; // Which way he looks.
	double target = -1.; // Where his snowball lands.
};

constexpr auto kStep = 0.11;
constexpr auto kRelease = 28;
constexpr auto kCellWidth = Pet::kCellWidth;
constexpr auto kCellHeight = Pet::kCellHeight;
constexpr auto kDot = 7. / 6.;
// He stands in the snow, a little above the edge.
constexpr auto kDepth = 6.;
constexpr auto kThrowing = std::array{
	0, 1, 2, 1, 2, 1, 2, 3, 4, 3, 4, 5, 6, 6, 7, 8, 9, 9 };
constexpr auto kParts = std::array{
	Part{ Move::Walk, 44, 0.5, true },
	Part{ Move::Scoop, 36, 0.5, true, 0.03 },
	Part{ Move::Walk, 44, 0., true },
	Part{ Move::Rest, 12, 0., false },
	Part{ Move::Scoop, 36, 0., false, 0.8 },
	Part{ Move::Rest, 20, 0., false },
	Part{ Move::Walk, 44, 0.5, false },
	Part{ Move::Scoop, 36, 0.5, false, 0.97 },
	Part{ Move::Walk, 44, 1., false },
	Part{ Move::Rest, 12, 1., true },
	Part{ Move::Scoop, 36, 1., true, 0.2 },
	Part{ Move::Rest, 20, 1., true },
};

[[nodiscard]] QPixmap &Worn() {
	static auto result = QPixmap();
	return result;
}

// One thing at one moment, in phone points from the left end of the edge; y grows upwards from it.
struct Thing {
	QRectF source;
	QPointF place;
	double size = 0.;
	double light = 1.;
	bool mirrored = false;
	bool pose = false;
};

struct Key {
	double at = 0.;
	double value = 0.;
};

template <size_t Count>
[[nodiscard]] double Between(const std::array<Key, Count> &keys, double at) {
	if (at <= keys.front().at) {
		return keys.front().value;
	}
	for (auto i = size_t(1); i != Count; ++i) {
		const auto &a = keys[i - 1];
		const auto &b = keys[i];
		if (at <= b.at) {
			return (b.at == a.at)
				? b.value
				: a.value + (b.value - a.value) * (at - a.at) / (b.at - a.at);
		}
	}
	return keys.back().value;
}

[[nodiscard]] double Way(const Pet::Edge &edge) {
	return (edge.way > 0.) ? std::min(edge.way, edge.width) : edge.width;
}

[[nodiscard]] double Walk(const Pet::Edge &edge) {
	return std::max(Way(edge) / edge.scale - kCellWidth * kDot, 0.);
}

// Crumbs that fly when he digs and when a ball bursts.
void Scatter(
		std::vector<Thing> &to,
		double since,
		double x,
		double way,
		double strength) {
	for (auto i = 0; i != 7; ++i) {
		const auto side = i / 3. - 1.;
		const auto high = strength * (7. + (i * 5 % 7) * 1.6);
		const auto away = strength * (side * 11. + way * 5.);
		const auto life = 3.4 + (i * 3 % 5) * 0.5;
		if (since < 0. || since > life) {
			continue;
		}
		const auto u = since / life;
		to.push_back({
			.source = QRectF(36. + 15. * (i % 3), 0., 15., 15.),
			.place = QPointF(x + away * u, 4. * high * u * (1. - u) - 1.),
			.size = 5.,
			.light = std::min(1., (1. - u) * 4.),
		});
	}
}

void Smoke(
		std::vector<Thing> &to,
		double since,
		double x,
		double size,
		double light) {
	if (since < 0. || since > 6.) {
		return;
	}
	to.push_back({
		.source = QRectF(81., 0., 66., 66.),
		.place = QPointF(x, 3. * size),
		.size = 22. * size * Between(
			std::array{ Key{ 0., 0.3 }, Key{ 1.5, 1. }, Key{ 6., 1.35 } },
			since),
		.light = light * Between(
			std::array{ Key{ 0., 1. }, Key{ 1.5, 0.8 }, Key{ 6., 0. } },
			since),
	});
}

[[nodiscard]] std::vector<Thing> ThingsAt(
		const Pet::Edge &edge,
		double time) {
	const auto walk = Walk(edge);
	auto total = 0;
	for (const auto &part : kParts) {
		total += part.steps;
	}
	auto at = std::fmod(std::max(time, 0.) / kStep, double(total));
	auto from = kParts.back().end;
	auto part = kParts.data();
	while (at >= part->steps) {
		at -= part->steps;
		from = part->end;
		++part;
	}
	const auto width = kCellWidth * kDot;
	const auto x = width / 2. + walk * (from
		+ (part->end - from) * at / part->steps);
	const auto step = int(at);
	const auto pose = edge.asleep
		? 25 // Closed eyes in the original resting sequence.
		: (part->move == Move::Walk)
		? (36 + step % 4)
		: (part->move == Move::Rest)
		? (16 + step / 2 % 10)
		: edge.throws
		? (26 + kThrowing[step / 2 % kThrowing.size()])
		: (16 + step / 2 % 10);
	auto result = std::vector<Thing>();
	result.push_back({
		.source = QRectF(pose * 84., 0., 84., 72.),
		.place = QPointF(x, (edge.throws ? kDepth : 0.) + kCellHeight * kDot / 2.),
		.size = width,
		.mirrored = part->left,
		.pose = true,
	});
	if (part->target < 0. || !edge.throws || edge.asleep) {
		return result;
	}
	const auto way = part->left ? -1. : 1.;
	const auto hand = [&](double side, double up) {
		return QPointF(x + way * side * kDot, kDepth + up * kDot);
	};
	const auto start = hand(17., 21.);
	const auto end = QPointF(width / 2. + walk * part->target, kDepth - 2.);
	const auto away = std::abs(end.x() - start.x());
	const auto air = std::clamp(away / 26., 5., 7.9);
	const auto landed = at - kRelease - air;
	auto ball = QPointF();
	if (at < kRelease) {
		struct Spot {
			double at = 0.;
			QPointF place;
		};
		const auto spots = std::array{
			Spot{ 0., hand(18., 3.) },
			Spot{ 13., hand(18., 3.) },
			Spot{ 14.5, hand(20., 14.) },
			Spot{ 21.5, hand(20., 14.) },
			Spot{ 22.3, hand(3., 37.) },
			Spot{ 23., hand(-13., 22.) },
			Spot{ kRelease - 1., hand(-13., 22.) },
			Spot{ kRelease - 0.5, hand(3., 37.) },
			Spot{ kRelease, start },
		};
		for (auto i = size_t(1); i != spots.size(); ++i) {
			if (at <= spots[i].at) {
				const auto &a = spots[i - 1];
				const auto &b = spots[i];
				ball = a.place
					+ (b.place - a.place) * (at - a.at) / (b.at - a.at);
				break;
			}
		}
	} else {
		const auto u = std::min((at - kRelease) / air, 1.);
		const auto high = 10. + away * 0.09;
		ball = QPointF(
			start.x() + (end.x() - start.x()) * u,
			start.y() + (end.y() - start.y()) * u * u
				+ 4. * high * u * (1. - u));
	}
	const auto light = (landed >= 0.) ? 0. : std::clamp(at * 2. - 4., 0., 1.);
	if (light > 0.) {
		result.push_back({
			.source = QRectF(0., 0., 36., 36.),
			.place = ball,
			.size = 12. * kDot * Between(std::array{
				Key{ 2., 0.2 }, Key{ 4., 0.45 }, Key{ 6., 0.45 },
				Key{ 8., 0.72 }, Key{ 10., 0.72 }, Key{ 12., 1. },
				Key{ 16., 1. }, Key{ 17., 0.86 }, Key{ 18., 1. },
				Key{ 19., 0.88 }, Key{ 20., 0.95 },
			}, at),
			.light = light,
		});
	}
	const auto dug = hand(18., 0.).x();
	Smoke(result, at - 6., dug, 0.55, 0.6);
	Smoke(result, landed, end.x(), 1., 0.95);
	Scatter(result, at - 2., dug, way, 0.55);
	Scatter(result, at - 10., dug, way, 0.55);
	Scatter(result, landed, end.x(), way, 1.);
	return result;
}

[[nodiscard]] QRectF RectOf(const Thing &thing, const Pet::Edge &edge) {
	const auto width = thing.size * edge.scale;
	const auto height = width * thing.source.height() / thing.source.width();
	return QRectF(
		edge.left
			+ (edge.width - Way(edge)) / 2.
			+ thing.place.x() * edge.scale
			- width / 2.,
		edge.top - thing.place.y() * edge.scale - height / 2.,
		width,
		height);
}

} // namespace

QPixmap Picture(const char *name) {
	return QPixmap(QStringLiteral(":/gui/pingo/")
		+ QString::fromLatin1(name));
}

void Pet::Wear(const QPixmap &poses) {
	Worn() = poses;
}

Pet::Pet()
: _poses(Picture("pingo-walk.png"))
, _ball(Picture("pingo-snowball.png")) {
}

double Pet::Height(const Edge &edge) {
	return (kDepth + 48. * kDot
		+ Walk(edge) * 0.09) * edge.scale;
}

double Pet::finishThrow(double time) {
	auto total = 0;
	for (const auto &part : kParts) {
		total += part.steps;
	}
	auto at = std::fmod(time / kStep, double(total));
	for (const auto &part : kParts) {
		if (at < part.steps) {
			return (part.move == Move::Scoop) ? (part.steps - at) * kStep : 0.;
		}
		at -= part.steps;
	}
	return 0.;
}

Ledge::Ledge() : _picture(Picture("pingo-ledge.png")) {
}

void Ledge::paint(
		QPainter &p,
		double left,
		double top,
		double width,
		double scale) {
	const auto ratio = p.device()->devicePixelRatioF();
	const auto size = QSize(
		int(std::ceil(width * ratio)),
		int(std::ceil(26. * scale * ratio)));
	if (size.width() < 8) {
		return;
	}
	if (_laid.size() != size) {
		// The corners keep their shape, the middle is as long as the edge.
		_laid = QPixmap(size);
		_laid.fill(Qt::transparent);
		auto q = QPainter(&_laid);
		q.setRenderHint(QPainter::SmoothPixmapTransform);
		const auto corner = 0.08 * _picture.width();
		const auto wide = std::min(
			corner * size.height() / _picture.height(),
			size.width() / 2.);
		const auto high = double(_picture.height());
		q.drawPixmap(
			QRectF(wide, 0., size.width() - 2 * wide, size.height()),
			_picture,
			QRectF(corner, 0., _picture.width() - 2 * corner, high));
		// Drawn over one another by a pixel, so no seam is seen.
		q.setCompositionMode(QPainter::CompositionMode_Source);
		const auto more = _picture.height() / double(size.height());
		q.drawPixmap(
			QRectF(0., 0., wide + 1., size.height()),
			_picture,
			QRectF(0., 0., corner + more, high));
		q.drawPixmap(
			QRectF(size.width() - wide - 1., 0., wide + 1., size.height()),
			_picture,
			QRectF(_picture.width() - corner - more, 0., corner + more, high));
	}
	p.drawPixmap(
		QRectF(
			left,
			top - 13. * scale,
			size.width() / ratio,
			size.height() / ratio),
		_laid,
		QRectF(_laid.rect()));
}

void Pet::paintSnow(QPainter &p, const Edge &edge) {
	_ledge.paint(p, edge.left, edge.top, edge.width, edge.snow);
}

void Pet::paint(QPainter &p, const Edge &edge, double time) {
	const auto smooth = p.testRenderHint(QPainter::SmoothPixmapTransform);
	p.setRenderHint(QPainter::SmoothPixmapTransform);
	const auto opacity = p.opacity();
	for (const auto &thing : ThingsAt(edge, time)) {
		const auto rect = RectOf(thing, edge);
		p.setOpacity(opacity * thing.light);
		if (thing.mirrored) {
			p.save();
			p.translate(2. * rect.center().x(), 0.);
			p.scale(-1., 1.);
		}
		const auto &worn = Worn();
		if (!thing.pose) {
			p.drawPixmap(rect, _ball, thing.source);
		} else if (worn.isNull()) {
			p.drawPixmap(rect, _poses, thing.source);
		} else {
			const auto pose = int(thing.source.x() / thing.source.width());
			const auto width = worn.width() / double(kColumns);
			const auto height = worn.height() * kColumns / double(kPoses);
			p.drawPixmap(rect, worn, QRectF(
				(pose % kColumns) * width,
				(pose / kColumns) * height,
				width,
				height));
		}
		if (thing.mirrored) {
			p.restore();
		}
		if (thing.pose && edge.asleep) {
			p.save();
			auto font = p.font();
			font.setPixelSize(int(11 * edge.scale));
			font.setBold(true);
			p.setFont(font);
			const auto at = QPointF(
				rect.center().x() + ((rect.center().x() > edge.width / 2.) ? -24. : 7.) * edge.scale,
				rect.top() + 10. * edge.scale);
			p.setPen(QColor(0, 0, 0, 165));
			p.drawText(at + QPointF(0., edge.scale), QStringLiteral("z Z"));
			p.setPen(Qt::white);
			p.drawText(at, QStringLiteral("z Z"));
			p.restore();
		}
		if (thing.pose && edge.throws) {
			// The snow in front of him hides his soles, a ball that lands goes into it.
			p.setOpacity(opacity);
			paintSnow(p, edge);
		}
	}
	p.setOpacity(opacity);
	p.setRenderHint(QPainter::SmoothPixmapTransform, smooth);
}

QRectF Pet::bounds(const Edge &edge, double time) const {
	auto result = QRectF();
	for (const auto &thing : ThingsAt(edge, time)) {
		result = result.united(RectOf(thing, edge));
	}
	return result.adjusted(-2., -2., 2., 2.);
}

} // namespace PingoGram
