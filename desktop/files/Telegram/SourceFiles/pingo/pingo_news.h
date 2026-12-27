// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

#include "pingo/pingo_page.h"

class QAbstractButton;
class QLabel;
class QScrollArea;

namespace PingoGram {

// What a build brings.
struct NewsText {
	struct Added {
		QString title;
		QString text;
	};
	struct Fixed {
		QString about;
		std::vector<QString> what;
	};
	std::vector<Added> added;
	std::vector<Fixed> fixed;
};

// The window about a newer PingoGram: Pingo walks over the snow, and beside him is everything that is new. In a narrow
// window he goes above it.
class News final : public QWidget {
public:
	enum class Stage {
		Offered,
		Loading,
		Placing,
		Ready,
		Failed,
	};

	News(QWidget *parent, PageLook look, const NewsText &text);

	// `done` is 0 to 1, `words` say how it goes.
	void setStage(Stage stage, double done = 0., const QString &words = {});
	[[nodiscard]] QSize wanted(QSize window) const;

	// Offered: get it. Ready: start anew. Failed: once more.
	std::function<void()> agreed;
	// Every other way out.
	std::function<void()> closed;

protected:
	void paintEvent(QPaintEvent *e) override;
	void resizeEvent(QResizeEvent *e) override;
	void keyPressEvent(QKeyEvent *e) override;
	bool event(QEvent *e) override;

private:
	class Button;
	class Lines;

	[[nodiscard]] double px(double value) const;
	[[nodiscard]] bool wide() const;
	[[nodiscard]] QRectF sceneRect() const;
	[[nodiscard]] QRectF barRect() const;
	[[nodiscard]] Pet::Edge edge() const;
	void updateTimer();

	const PageLook _look;
	Pet _pet;
	QPixmap _photo; // At the size it is shown.
	QScrollArea *_scroll = nullptr;
	Lines *_lines = nullptr;
	QLabel *_words = nullptr;
	Button *_later = nullptr;
	Button *_agree = nullptr;
	Stage _stage = Stage::Offered;
	double _done = 0.;
	QRect _drawn;

	QTimer _timer;
	QElapsedTimer _clock;

};

} // namespace PingoGram
