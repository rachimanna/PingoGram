// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_skin.h"

#include "pingo/pingo_pet.h"

#include <QtCore/QRectF>
#include <QtCore/QString>
#include <QtGui/QImageReader>
#include <QtGui/QPainter>
#include <QtGui/QPainterPath>

#include <algorithm>
#include <array>
#include <cmath>
#include <optional>
#include <vector>

namespace PingoGram {
namespace {

constexpr auto kReadSide = 1024;
constexpr auto kFigureSide = 512.;
// How far a colour may be from the background's and still belong to it.
constexpr auto kSameColor = 30;

[[nodiscard]] QRgb At(const QImage &image, int x, int y) {
	return reinterpret_cast<const QRgb*>(image.constScanLine(y))[x];
}

[[nodiscard]] QRect Filled(const QImage &image) {
	auto left = image.width(), right = -1, top = image.height(), bottom = -1;
	for (auto y = 0; y != image.height(); ++y) {
		for (auto x = 0; x != image.width(); ++x) {
			if (qAlpha(At(image, x, y)) > 100) {
				left = std::min(left, x);
				right = std::max(right, x);
				top = std::min(top, y);
				bottom = std::max(bottom, y);
			}
		}
	}
	return (right > left && bottom > top)
		? QRect(left, top, right - left + 1, bottom - top + 1)
		: QRect();
}

[[nodiscard]] bool IsCutOut(const QImage &image) {
	auto empty = 0;
	for (auto y = 0; y != image.height(); ++y) {
		for (auto x = 0; x != image.width(); ++x) {
			empty += (qAlpha(At(image, x, y)) < 16) ? 1 : 0;
		}
	}
	return empty > image.width() * image.height() / 20;
}

[[nodiscard]] int Between(QRgb a, QRgb b) {
	return std::max({
		std::abs(qRed(a) - qRed(b)),
		std::abs(qGreen(a) - qGreen(b)),
		std::abs(qBlue(a) - qBlue(b)),
	});
}

// Without an even background around the figure, as on a drawing. Null if there is none.
[[nodiscard]] QImage WithoutBackground(const QImage &photo) {
	const auto width = photo.width();
	const auto height = photo.height();
	auto edge = std::vector<QPoint>();
	for (auto x = 0; x != width; ++x) {
		edge.push_back({ x, 0 });
		// The feet may stand on the lower edge.
	}
	for (auto y = 1; y != height; ++y) {
		edge.push_back({ 0, y });
		edge.push_back({ width - 1, y });
	}
	const auto middle = [&](auto channel) {
		auto values = std::vector<int>();
		values.reserve(edge.size());
		for (const auto &point : edge) {
			values.push_back(channel(At(photo, point.x(), point.y())));
		}
		std::nth_element(
			values.begin(),
			values.begin() + values.size() / 2,
			values.end());
		return values[values.size() / 2];
	};
	const auto color = qRgb(
		middle([](QRgb c) { return qRed(c); }),
		middle([](QRgb c) { return qGreen(c); }),
		middle([](QRgb c) { return qBlue(c); }));
	const auto same = std::count_if(edge.begin(), edge.end(), [&](QPoint at) {
		return Between(At(photo, at.x(), at.y()), color) <= kSameColor;
	});
	if (same * 10 < int(edge.size()) * 9) {
		return {};
	}
	auto taken = std::vector<bool>(size_t(width) * height);
	auto next = std::vector<QPoint>();
	const auto visit = [&](int x, int y) {
		if (x < 0 || y < 0 || x >= width || y >= height) {
			return;
		}
		const auto index = size_t(y) * width + x;
		if (!taken[index]
			&& Between(At(photo, x, y), color) <= kSameColor) {
			taken[index] = true;
			next.push_back({ x, y });
		}
	};
	for (const auto &point : edge) {
		visit(point.x(), point.y());
	}
	auto removed = 0;
	while (!next.empty()) {
		const auto at = next.back();
		next.pop_back();
		++removed;
		visit(at.x() - 1, at.y());
		visit(at.x() + 1, at.y());
		visit(at.x(), at.y() - 1);
		visit(at.x(), at.y() + 1);
	}
	const auto all = width * height;
	if (removed < all / 20 || removed > all * 97 / 100) {
		return {};
	}
	auto result = photo;
	for (auto y = 0; y != height; ++y) {
		const auto line = reinterpret_cast<QRgb*>(result.scanLine(y));
		for (auto x = 0; x != width; ++x) {
			if (taken[size_t(y) * width + x]) {
				line[x] = 0;
			}
		}
	}
	return result;
}

// The middle of the photo with round corners.
[[nodiscard]] QImage Card(const QImage &photo) {
	const auto side = std::min(photo.width(), photo.height());
	auto result = QImage(side, side, QImage::Format_ARGB32_Premultiplied);
	result.fill(Qt::transparent);
	auto p = QPainter(&result);
	p.setRenderHint(QPainter::Antialiasing);
	auto path = QPainterPath();
	path.addRoundedRect(QRectF(0, 0, side, side), side * 0.24, side * 0.24);
	p.setClipPath(path);
	p.drawImage(
		QPoint(),
		photo,
		QRect(
			(photo.width() - side) / 2,
			(photo.height() - side) / 2,
			side,
			side));
	return result;
}

[[nodiscard]] QImage Outlined(const QImage &figure) {
	const auto scale = std::min(
		1.,
		kFigureSide / std::max(figure.width(), figure.height()));
	const auto width = figure.width() * scale;
	const auto height = figure.height() * scale;
	const auto edge = std::ceil(height / 45.);
	// He stands on the lowest row; there is no edge under his feet.
	const auto size = QSize(
		int(std::ceil(width + 2 * edge)),
		int(std::ceil(height + edge)));
	const auto place = QRectF(edge, size.height() - height, width, height);
	auto shade = QImage(size, QImage::Format_ARGB32_Premultiplied);
	shade.fill(Qt::transparent);
	{
		auto p = QPainter(&shade);
		p.setRenderHint(QPainter::SmoothPixmapTransform);
		for (auto i = 0; i != 20; ++i) {
			const auto angle = i / 10. * 3.14159265358979;
			p.drawImage(
				place.translated(
					std::cos(angle) * edge,
					std::sin(angle) * edge),
				figure);
		}
		p.setCompositionMode(QPainter::CompositionMode_SourceIn);
		p.fillRect(shade.rect(), Qt::white);
		p.setCompositionMode(QPainter::CompositionMode_SourceOver);
		p.drawImage(place, figure);
	}
	return shade;
}

struct Legs {
	double hip = 0.; // Where they part, from the top.
	double middle = 0.; // Between them, from the left.
};

[[nodiscard]] std::optional<Legs> FindLegs(const QImage &figure) {
	const auto width = figure.width();
	const auto height = figure.height();
	auto hip = height;
	auto middles = 0.;
	auto rows = 0;
	auto missed = 0;
	for (auto y = height - 1; y > height * 45 / 100; --y) {
		auto runs = std::vector<std::pair<int, int>>();
		auto start = -1;
		for (auto x = 0; x <= width; ++x) {
			const auto filled = (x < width)
				&& (qAlpha(At(figure, x, y)) > 128);
			if (filled && start < 0) {
				start = x;
			} else if (!filled && start >= 0) {
				if (x - start > width / 25) {
					runs.push_back({ start, x });
				}
				start = -1;
			}
		}
		if (runs.size() == 2) {
			hip = y;
			middles += (runs[0].second + runs[1].first) / 2.;
			++rows;
			missed = 0;
		} else if (++missed > height / 20) {
			break;
		}
	}
	if (rows <= height / 20) {
		return std::nullopt;
	}
	return Legs{
		.hip = std::min(0.93, hip / double(height)),
		.middle = middles / rows / width,
	};
}

enum class Step {
	None,
	Left,
	Right,
	Both,
};

// How he stands in every pose of the penguin's picture: how high, how far he leans, how much he squats and which leg
// is up. The same as on the phone (PingoSkin.swift).
struct Stance {
	double lift = 0.;
	double lean = 0.;
	double height = 1.;
	Step step = Step::None;
};
constexpr auto kStances = std::array<Stance, Pet::kPoses>{ {
	// He skates.
	{ 0, 3, 1 }, { 0, 5, 0.98, Step::Left }, { 0, 6, 0.97, Step::Left },
	{ 0, 6, 1, Step::Left }, { 0, 6, 1, Step::Left }, { 0, 6, 1, Step::Left },
	{ 0, 4, 1, Step::Left }, { 0, 3, 1 },
	// He jumps.
	{ 0, 0, 0.94 }, { 0, 0, 0.92 }, { 2, 0, 1, Step::Both },
	{ 3, 0, 1, Step::Both }, { 3, 0, 1, Step::Both }, { 2, 0, 1, Step::Both },
	{ 0, 0, 0.92 }, { 0, 0, 1 },
	// He rests.
	{ 0, 0, 1 }, { 0, 0, 1 }, { 0, 0, 0.985 }, { 0, 0, 0.985 }, { 0, -2, 1 },
	{ 0, -3, 1 }, { 0, -2, 1 }, { 0, 0, 0.985 }, { 0, 0, 0.985 }, { 0, 0, 1 },
	// He throws.
	{ 0, 10, 0.93 }, { 0, 14, 0.9 }, { 0, 14, 0.9 }, { 0, 2, 1 }, { 0, 0, 1 },
	{ 0, -8, 0.98 }, { 0, -11, 0.98 }, { 0, 11, 1, Step::Right },
	{ 0, 6, 0.97 }, { 0, 0, 1 },
	// He walks.
	{ 0, 0, 1 }, { 0.5, 3, 1, Step::Left }, { 0, 0, 1 },
	{ 0.5, -3, 1, Step::Right },
} };

} // namespace

QImage SkinFigure(const QString &path) {
	auto reader = QImageReader(path);
	reader.setAutoTransform(true);
	reader.setDecideFormatFromContent(true);
	const auto size = reader.size();
	if (std::max(size.width(), size.height()) > kReadSide) {
		reader.setScaledSize(
			size.scaled(kReadSide, kReadSide, Qt::KeepAspectRatio));
	}
	auto photo = reader.read();
	if (photo.isNull() || photo.width() < 8 || photo.height() < 8) {
		return {};
	}
	if (std::max(photo.width(), photo.height()) > kReadSide) {
		photo = photo.scaled(
			kReadSide,
			kReadSide,
			Qt::KeepAspectRatio,
			Qt::SmoothTransformation);
	}
	photo.setDevicePixelRatio(1.);
	photo = std::move(photo).convertToFormat(
		QImage::Format_ARGB32_Premultiplied);
	const auto cut = IsCutOut(photo) ? photo : WithoutBackground(photo);
	const auto bounds = cut.isNull() ? QRect() : Filled(cut);
	return Outlined(bounds.isEmpty() ? Card(photo) : cut.copy(bounds));
}

QImage SkinPoses(const QImage &figure, double dot) {
	const auto s = std::max(1., std::round(dot));
	const auto width = Pet::kCellWidth * s;
	const auto height = Pet::kCellHeight * s;
	auto result = QImage(
		int(width) * Pet::kColumns,
		int(height) * (Pet::kPoses / Pet::kColumns),
		QImage::Format_ARGB32_Premultiplied);
	result.fill(Qt::transparent);
	if (figure.isNull()) {
		return {};
	}
	const auto legs = FindLegs(figure);
	const auto hip = legs ? legs->hip : 1.;
	const auto middle = legs ? legs->middle : 0.5;
	const auto w = double(figure.width());
	const auto h = double(figure.height());
	const auto fit = std::min(32. * s / h, 28. * s / w);
	// First to the size he is shown at: much smaller at once would look rough.
	const auto small = figure.scaled(
		QSize(
			std::max(int(std::round(w * fit)), 1),
			std::max(int(std::round(h * fit)), 1)),
		Qt::IgnoreAspectRatio,
		Qt::SmoothTransformation);
	const auto sw = double(small.width());
	const auto sh = double(small.height());
	const auto legHeight = sh * (1. - hip);
	const auto bodyPart = std::min(1., hip + 0.01);
	auto p = QPainter(&result);
	p.setRenderHint(QPainter::SmoothPixmapTransform);
	p.setRenderHint(QPainter::Antialiasing);
	for (auto i = 0; i != int(kStances.size()); ++i) {
		const auto &stance = kStances[i];
		const auto left = (stance.step == Step::Left);
		const auto right = (stance.step == Step::Right);
		const auto both = (stance.step == Step::Both);
		// Without legs to move he hops along.
		const auto hop = (!legs && (left || right)) ? 2.2 : 0.;
		p.save();
		p.translate((i % Pet::kColumns) * width, (i / Pet::kColumns) * height);
		p.setClipRect(QRectF(0., 0., width, height));
		p.translate(width / 2., height - (stance.lift + hop) * s);
		p.scale(1. / std::sqrt(stance.height), stance.height);
		const auto up = 1.8 * s;
		if (legs) {
			p.drawImage(
				QRectF(
					-sw / 2.,
					-legHeight - ((left || both) ? up : 0.),
					sw * middle,
					legHeight),
				small,
				QRectF(0., sh * hip, sw * middle, legHeight));
			p.drawImage(
				QRectF(
					sw * (middle - 0.5),
					-legHeight - ((right || both) ? up : 0.),
					sw * (1. - middle),
					legHeight),
				small,
				QRectF(sw * middle, sh * hip, sw * (1. - middle), legHeight));
		}
		p.translate(0., -legHeight);
		p.rotate(stance.lean);
		p.drawImage(
			QRectF(-sw / 2., -sh * hip, sw, sh * bodyPart),
			small,
			QRectF(0., 0., sw, sh * bodyPart));
		p.restore();
	}
	return result;
}

} // namespace PingoGram
