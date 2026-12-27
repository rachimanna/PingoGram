// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_card.h"

#include <QtCore/QDate>
#include <QtGui/QFontMetricsF>
#include <QtGui/QPainter>

#include <algorithm>
#include <array>

namespace PingoGram {
namespace {

// All in phone points.
constexpr auto kSide = 14.; // From the window to the plate.
constexpr auto kAbove = 12.; // The snow sticks out here.
constexpr auto kPlate = 62.;
constexpr auto kBelow = 4.;
constexpr auto kInside = 16.;
constexpr auto kSnow = 0.72;

constexpr auto kMonths = std::array{
	"января", "февраля", "марта", "апреля", "мая", "июня", "июля",
	"августа", "сентября", "октября", "ноября", "декабря" };

// The form of a word after a number.
[[nodiscard]] QString Form(
		int number,
		const char *one,
		const char *few,
		const char *many) {
	const auto last = number % 10;
	const auto two = number % 100;
	return QString::fromUtf8((last == 1 && two != 11)
		? one
		: (last >= 2 && last <= 4 && (two < 12 || two > 14))
		? few
		: many);
}

[[nodiscard]] QFont Sized(QFont font, double pixels) {
	font.setPixelSize(std::max(int(std::round(pixels)), 1));
	return font;
}

} // namespace

void AccountCard::setMade(Made made, const QDate &today) {
	if (!made.month) {
		_title = _since = QString();
		return;
	}
	const auto months = std::max(
		(today.year() - made.year) * 12 + today.month() - made.month,
		1);
	const auto years = months / 12;
	const auto number = years ? years : months;
	_title = QString::number(number)
		+ ' '
		+ (years
			? Form(years, "год", "года", "лет")
			: Form(months, "месяц", "месяца", "месяцев"))
		+ QString::fromUtf8(" в Telegram");
	_since = QString::fromUtf8(made.exact ? "с " : "примерно с ")
		+ QString::fromUtf8(kMonths[std::clamp(made.month, 1, 12) - 1])
		+ ' '
		+ QString::number(made.year);
}

int AccountCard::Height(double scale) {
	return int(std::ceil((kAbove + kPlate + kBelow) * scale));
}

QRectF AccountCard::button(const Look &look, double width) const {
	const auto s = look.scale;
	const auto number = QFontMetricsF(
		Sized(look.semibold, 14. * s)).horizontalAdvance(_id);
	const auto wide = std::max(number, 82. * s) + 20. * s;
	const auto left = _title.isEmpty()
		? (kSide + kInside - 10.) * s
		: width - (kSide + kInside - 10.) * s - wide;
	return QRectF(left, (kAbove + 9.) * s, wide, (kPlate - 16.) * s);
}

QString AccountCard::spoken() const {
	return (_title.isEmpty() ? QString() : (_title + ", " + _since + ". "))
		+ QString::fromUtf8("ID ")
		+ _id;
}

void AccountCard::paint(
		QPainter &p,
		const Look &look,
		double width,
		bool over,
		bool focused) {
	const auto s = look.scale;
	const auto plate = QRectF(
		kSide * s,
		kAbove * s,
		width - 2. * kSide * s,
		kPlate * s);
	p.setRenderHint(QPainter::Antialiasing);
	p.setPen(Qt::NoPen);
	p.setBrush(look.plate);
	p.drawRoundedRect(plate, 12. * s, 12. * s);
	_ledge.paint(p, plate.left() - s, plate.top(), plate.width() + 2 * s, kSnow * s);

	const auto big = Sized(look.semibold, 14. * s);
	const auto small = Sized(look.regular, 12. * s);
	const auto top = QRectF(0., plate.top() + 13. * s, 0., 20. * s);
	const auto low = QRectF(0., plate.top() + 33. * s, 0., 17. * s);
	const auto place = [](QRectF row, double left, double right) {
		row.setLeft(left);
		row.setRight(right);
		return row;
	};

	const auto part = button(look, width);
	if (over || focused) {
		p.setBrush(over ? QBrush(look.over) : QBrush(Qt::NoBrush));
		p.setPen(focused ? QPen(look.accent, 2. * s) : QPen(Qt::NoPen));
		p.drawRoundedRect(part, 8. * s, 8. * s);
	}
	const auto left = part.left() + 10. * s;
	const auto right = part.right() - 10. * s;
	const auto side = _title.isEmpty() ? Qt::AlignLeft : Qt::AlignRight;
	p.setFont(big);
	p.setPen(look.accent);
	p.drawText(place(top, left, right), side | Qt::AlignVCenter, _id);
	p.setFont(small);
	p.setPen(look.secondary);
	p.drawText(
		place(low, left, right),
		side | Qt::AlignVCenter,
		QString::fromUtf8(over ? "Скопировать" : "ID"));

	if (!_title.isEmpty()) {
		const auto from = plate.left() + kInside * s;
		const auto till = part.left();
		const auto line = [&](
				const QRectF &row,
				const QFont &font,
				const QColor &color,
				const QString &text) {
			p.setFont(font);
			p.setPen(color);
			p.drawText(
				place(row, from, till),
				Qt::AlignLeft | Qt::AlignVCenter,
				QFontMetricsF(font).elidedText(
					text,
					Qt::ElideRight,
					till - from));
		};
		line(top, big, look.text, _title);
		line(low, small, look.secondary, _since);
	}
}

} // namespace PingoGram
