// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

#include <QtGui/QImage>

class QByteArray;

namespace PingoGram {

// The user's own picture in Pingo's place. A picture without a background is ready as it is; an even background is
// taken away; any other photo becomes a card with round corners.

// Reads a file and makes the figure of it, with a white edge like a sticker. Null if it is not a picture.
[[nodiscard]] QImage SkinFigure(const QString &path);

// The figure in all the poses of the penguin, for Pet::Wear. `dot` is how many pixels one phone point takes.
[[nodiscard]] QImage SkinPoses(const QImage &figure, double dot);

} // namespace PingoGram
