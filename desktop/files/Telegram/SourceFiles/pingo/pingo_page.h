// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

#include "pingo/pingo_pet.h"

#include <QtCore/QElapsedTimer>
#include <QtCore/QTimer>
#include <QtGui/QFont>
#include <QtGui/QPixmap>
#include <QtWidgets/QWidget>

#include <functional>
#include <memory>
#include <optional>
#include <vector>

class QLineEdit;

namespace PingoGram {

// A list that opens inside the card: words, ready answers or voices.
struct PageList {
	QString title;
	QString empty; // What is said when there is nothing in it.
	std::function<std::vector<QString>()> items;
	std::function<QString(int)> note;
	// With these the user writes the list.
	QString hint;
	std::function<bool(const QString&)> add;
	std::function<void(int)> remove;
	// With these the user chooses one.
	std::function<int()> chosen;
	std::function<void(int)> choose;
};

struct PageRow {
	QString title;
	QString note;
	std::function<bool()> get;
	std::function<void(bool)> set;
	std::function<QString()> value;
	std::shared_ptr<PageList> list;
	std::function<bool()> enabled; // Always, if it is not there.
};

struct PageSection {
	QString title;
	std::function<QString()> summary;
	const char *photo = nullptr;
	const char *night = nullptr; // Another photo for the dark theme.
	QPointF focus; // What stays in sight while the photo is a narrow strip.
	int shade = 60; // How dark the photo gets behind the title, for white letters to be read. Up to 255.
	std::vector<PageRow> rows;
};

struct PageLook {
	QFont regular;
	QFont semibold;
	double scale = 1.;
	bool dark = false;
	bool calm = false; // Nothing moves.
};

// The settings of PingoGram: every section is a photo over the whole height of the window. The open one is wide and has
// its settings on it, the others are strips beside it. In a narrow window they lie one under another.
class Page final : public QWidget {
public:
	Page(
		QWidget *parent,
		PageLook look,
		std::vector<PageSection> sections,
		std::function<void()> close);
	~Page();

	void open(int section, bool animated = true);
	[[nodiscard]] int section() const {
		return _open;
	}
	// Something changed that the page did not do itself.
	void refresh();
	// Leaves the list if one is open. False: there was none.
	bool back();

protected:
	void paintEvent(QPaintEvent *e) override;
	void resizeEvent(QResizeEvent *e) override;
	void mouseMoveEvent(QMouseEvent *e) override;
	void mousePressEvent(QMouseEvent *e) override;
	void mouseReleaseEvent(QMouseEvent *e) override;
	void leaveEvent(QEvent *e) override;
	void wheelEvent(QWheelEvent *e) override;
	void keyPressEvent(QKeyEvent *e) override;
	bool event(QEvent *e) override;

private:
	struct Colors;
	struct Spot {
		enum class Type {
			None,
			Close,
			Section,
			Row,
			Back,
			Add,
			Item,
		};
		Type type = Type::None;
		int index = -1;

		friend inline bool operator==(const Spot&, const Spot&) = default;
	};
	struct Line {
		QRectF rect; // In the card, before scrolling.
		double noteHeight = 0.;
	};

	[[nodiscard]] double px(double value) const;
	[[nodiscard]] QFont font(double size, bool semibold = false) const;
	[[nodiscard]] Colors colors() const;
	[[nodiscard]] bool wide() const;
	[[nodiscard]] double headerHeight() const;
	[[nodiscard]] double stripSize() const;
	[[nodiscard]] QSizeF openSize() const;
	[[nodiscard]] double openness(int section) const;
	[[nodiscard]] QRectF sectionRect(int section) const;
	[[nodiscard]] QRectF closeRect() const;
	[[nodiscard]] QRectF cardRect() const;
	[[nodiscard]] QRectF listArea() const;
	[[nodiscard]] QRectF backRect() const;
	[[nodiscard]] QRectF addRect() const;
	[[nodiscard]] QRectF spotRect(Spot spot) const;
	[[nodiscard]] Pet::Edge edge() const;
	[[nodiscard]] double fixedHeight() const;
	[[nodiscard]] double maxScroll() const;
	[[nodiscard]] bool rowEnabled(int index) const;
	[[nodiscard]] Spot spotAt(QPointF point) const;
	[[nodiscard]] std::vector<Spot> stops() const;

	void layoutCard();
	void placeField();
	void scrollTo(double value);
	void reveal(Spot spot);
	void activate(Spot spot);
	void openList(std::shared_ptr<PageList> list);
	void setOver(QPointF point);
	void addWord();
	void tick();
	void updateTimer();
	[[nodiscard]] const QPixmap &photo(int section);

	void paintSection(QPainter &p, int section);
	void paintSnow(QPainter &p, const QRectF &rect);
	void paintCard(QPainter &p, double opacity);
	void paintRow(QPainter &p, const Line &line, int index);
	void paintItem(QPainter &p, const Line &line, int index);
	void paintSwitch(QPainter &p, QRectF rect, double on, bool enabled);
	void paintBackArrow(QPainter &p, QPointF center, double size);
	void paintFocus(QPainter &p, QRectF rect, double radius);

	const PageLook _look;
	const std::vector<PageSection> _sections;
	const std::function<void()> _close;
	double _fit = 1.; // How much larger everything is in a large window.
	Pet _pet;
	const QPixmap _crystals;

	int _open = 0;
	std::vector<double> _from; // How open every section was when the last one was chosen.
	double _moved = 1.;
	std::vector<QPixmap> _photos;
	QSize _photoSize;

	std::shared_ptr<PageList> _list;
	std::vector<QString> _items;
	std::vector<Line> _lines;
	double _contentHeight = 0.;
	double _scroll = 0.;
	std::vector<double> _switches; // Where the knobs are, 0 to 1.
	QLineEdit *_field = nullptr;

	Spot _over, _pressed, _focused;
	bool _keyboard = false; // The user goes about with keys, so the focus is shown.

	QTimer _timer;
	QElapsedTimer _clock;
	qint64 _last = 0;

};

} // namespace PingoGram
