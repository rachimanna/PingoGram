// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

#include "pingo/pingo_pet.h"

#include <QtGui/QColor>
#include <QtGui/QFont>

class QDate;

namespace PingoGram {

// The plate in a person's profile: how long they have been in Telegram and their ID. A little snow lies on its upper
// edge. A click on the ID copies it.
class AccountCard final {
public:
	struct Look {
		QFont regular;
		QFont semibold;
		double scale = 1.;
		QColor plate;
		QColor text;
		QColor secondary;
		QColor accent;
		QColor over; // Under the ID while the mouse is there.
	};
	// The month counts from 1; 0 when nobody knows. Only Telegram itself knows it exactly.
	struct Made {
		int year = 0;
		int month = 0;
		bool exact = false;
	};

	void setMade(Made made, const QDate &today);
	void setId(const QString &id) {
		_id = id;
	}

	[[nodiscard]] static int Height(double scale);
	void paint(
		QPainter &p,
		const Look &look,
		double width,
		bool over,
		bool focused);
	// The part that copies.
	[[nodiscard]] QRectF button(const Look &look, double width) const;
	[[nodiscard]] QString spoken() const;

private:
	QString _title, _since, _id;
	Ledge _ledge;

};

} // namespace PingoGram
