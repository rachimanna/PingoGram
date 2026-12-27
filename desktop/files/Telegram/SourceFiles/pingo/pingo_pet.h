// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

#include <QtCore/QRectF>
#include <QtGui/QPixmap>

class QPainter;

namespace PingoGram {

// A picture of ours that is built into the program.
[[nodiscard]] QPixmap Picture(const char *name);

// Pixel Pingo walking along an edge that lies under snow: he digs, presses snowballs and throws them. The same steps,
// places and timing as on the phone (PingoChatPet.swift). It only draws; whoever owns him decides when.
class Pet final {
public:
	struct Edge {
		double left = 0.; // Where the snow begins.
		double top = 0.; // The edge itself.
		double width = 0.;
		double scale = 1.; // Of one phone point, for him and his snowballs.
		double snow = 1.; // The same for the snow on the edge.
		double way = 0.; // How wide he goes, in the middle of the edge. 0 is all of it.
		bool throws = true; // Without it he only walks, and there is no snow.
	};

	Pet();

	// How far above the edge he reaches when a ball flies highest.
	[[nodiscard]] static double Height(const Edge &edge);

	void paintSnow(QPainter &p, const Edge &edge);
	// `time` in seconds since he set out.
	void paint(QPainter &p, const Edge &edge, double time);
	// Everything that moves at this time, so only that much is drawn again.
	[[nodiscard]] QRectF bounds(const Edge &edge, double time) const;

private:
	const QPixmap _poses, _ledge, _ball;
	QPixmap _laid; // The snow at the width it is shown.

};

} // namespace PingoGram
