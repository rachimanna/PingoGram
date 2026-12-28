// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

#include <QtCore/QRectF>
#include <QtGui/QPixmap>
#include <QtGui/QRegion>

#include <array>
#include <vector>

class QPainter;

namespace PingoGram {

// Snow over a photo. `crystals` is the strip with their pictures; time in seconds.
void PaintSnowfall(
	QPainter &p,
	const QRectF &rect,
	const QPixmap &crystals,
	double scale,
	double time);

// Small snow for the chat: powder, crystals and a few large soft flakes, the same as on the phone. It only draws;
// whoever owns it decides when. The time of a flake is worked out from the clock, so nothing is counted between frames.
class Flakes final {
public:
	Flakes();

	// White would not show on light wallpaper, so there the snow is blue.
	void setDark(bool dark);
	void paint(
		QPainter &p,
		const QRectF &area,
		double scale,
		double time,
		const QRect &clip);
	// Every place where something is drawn at this time.
	[[nodiscard]] QRegion region(
		const QRectF &area,
		double scale,
		double time) const;

private:
	struct Flake {
		int picture = -1; // Which crystal, or powder.
		double size = 0.;
		double light = 1.;
		double x = 0.;
		double sway = 0.;
		double shift = 0.;
		double angle = 0.;
		double spin = 0.;
		double seconds = 0.; // From the top to the bottom.
		double phase = 0.;
		int turns = 1;
	};

	[[nodiscard]] static int Count(const QRectF &area, double scale);
	[[nodiscard]] static QRectF Place(
		const Flake &flake,
		const QRectF &area,
		double scale,
		double time);

	std::vector<Flake> _flakes;
	std::array<QPixmap, 6> _crystals;
	QPixmap _powder;
	int _dark = -1;

};

} // namespace PingoGram
