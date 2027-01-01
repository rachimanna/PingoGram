// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

#include <QtCore/QRectF>
#include <QtGui/QPixmap>

class QPainter;

namespace PingoGram {

// A picture of ours that is built into the program.
[[nodiscard]] QPixmap Picture(const char *name);

// Snow along an edge. Its corners keep their shape however long the edge is.
class Ledge final {
public:
	Ledge();
	void paint(
		QPainter &p,
		double left,
		double top,
		double width,
		double scale);

private:
	const QPixmap _picture;
	QPixmap _laid; // At the size it is shown.

};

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
		bool asleep = false;
	};

	Pet();

	// Another figure in his place, in all his poses, for every Pingo at once. Null brings the penguin back.
	static void Wear(const QPixmap &poses);
	static constexpr auto kPoses = 40;
	static constexpr auto kColumns = 10; // Of the other figure.
	static constexpr auto kCellWidth = 42.;
	static constexpr auto kCellHeight = 36.;

	// How far above the edge he reaches when a ball flies highest.
	[[nodiscard]] static double Height(const Edge &edge);
	[[nodiscard]] static double finishThrow(double time);

	void paintSnow(QPainter &p, const Edge &edge);
	// `time` in seconds since he set out.
	void paint(QPainter &p, const Edge &edge, double time);
	// Everything that moves at this time, so only that much is drawn again.
	[[nodiscard]] QRectF bounds(const Edge &edge, double time) const;

private:
	const QPixmap _poses, _ball;
	Ledge _ledge;

};

} // namespace PingoGram
