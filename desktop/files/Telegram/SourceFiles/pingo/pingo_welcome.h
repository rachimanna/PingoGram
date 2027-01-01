// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

#include "pingo/pingo_page.h"

#include <QtWidgets/QWidget>

#include <array>

namespace PingoGram {

// What lies behind the first screen and the ones for signing in: photos over the whole height of the window, the wide
// one in the middle. On the first screen it carries the name, later a card for whatever Telegram asks. It takes no
// clicks; the buttons are Telegram's own and lie above.
class Welcome final : public QWidget {
public:
	Welcome(QWidget *parent, PageLook look, QColor card);

	void setLook(PageLook look, QColor card);
	// Where the contents of a step begin, and the button on which Pingo walks.
	void setPlaces(int top, QRect button);
	void setNamed(bool named, bool animated);
	// The card takes the whole window if that is small.
	[[nodiscard]] QRect card() const;

protected:
	void paintEvent(QPaintEvent *e) override;
	bool event(QEvent *e) override;

private:
	struct Strip {
		const char *photo = nullptr;
		QPointF focus;
		QRect rect;
		QPixmap ready;
	};

	[[nodiscard]] double px(double value) const;
	[[nodiscard]] QFont font(double size, bool semibold) const;
	[[nodiscard]] Pet::Edge edge() const;
	void layoutStrips();
	void prepare(Strip &strip);
	void tick();
	void updateTimer();
	void paintSnow(QPainter &p);
	void paintName(QPainter &p);

	PageLook _look;
	QColor _card;
	Pet _pet;
	const QPixmap _crystals;
	const QPixmap _logo;
	std::array<Strip, 5> _strips; // The wide one is in the middle.
	int _top = 0;
	QRect _button;

	bool _named = true;
	double _shown = 1.; // How much of the name is there; the rest is the card.
	QTimer _timer;
	QElapsedTimer _clock;
	qint64 _last = 0;

};

} // namespace PingoGram
