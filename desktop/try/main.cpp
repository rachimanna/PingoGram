// Shows the settings page with settings that are only kept while it runs. With a folder it takes pictures and leaves.
#include "pingo/pingo_card.h"
#include "pingo/pingo_news.h"
#include "pingo/pingo_page.h"
#include "pingo/pingo_skin.h"
#include "pingo/pingo_snow.h"
#include "pingo/pingo_welcome.h"

#include <QtCore/QDate>
#include <QtCore/QDir>
#include <QtCore/QElapsedTimer>
#include <QtGui/QFontDatabase>
#include <QtGui/QPainter>
#include <QtTest/QTest>
#include <QtWidgets/QApplication>
#include <QtWidgets/QLabel>

#include <map>

using namespace PingoGram;

int main(int argc, char *argv[]) {
	auto app = QApplication(argc, argv);
	auto look = PageLook();
	const auto fonts = qEnvironmentVariable("PINGO_FONTS");
	for (const auto &file : { "OpenSans-Regular.ttf", "OpenSans-SemiBold.ttf" }) {
		QFontDatabase::addApplicationFont(fonts + '/' + file);
	}
	look.regular = QFont("Open Sans");
	look.semibold = look.regular;
	look.semibold.setWeight(QFont::DemiBold);

	static auto on = std::map<QString, bool>{ { "Удалённые сообщения", true }, { "Не в сети", true } };
	static auto words = std::vector<QString>{ "реклама", "розыгрыш", "казино" };
	static auto voice = 0;
	const auto toggle = [](const char *title, const char *note = "") {
		const auto key = QString::fromUtf8(title);
		return PageRow{
			.title = key,
			.note = QString::fromUtf8(note),
			.get = [=] { return on[key]; },
			.set = [=](bool value) { on[key] = value; },
		};
	};
	const auto filter = std::make_shared<PageList>(PageList{
		.title = "Слова",
		.empty = "Пока пусто. Напишите слово, и сообщения с ним спрячутся.",
		.items = [] { return words; },
		.hint = "Слово или фраза",
		.add = [](const QString &word) { words.push_back(word); return true; },
		.remove = [](int index) { words.erase(words.begin() + index); },
	});
	const auto voices = std::make_shared<PageList>(PageList{
		.title = "Голос",
		.items = [] { return std::vector<QString>{ "Алина", "Вера", "Соня", "Максим", "Борис", "Тимур", "Малыш", "Бабушка", "Дедушка", "Гелий", "Монстр", "Демон", "Робот", "Пришелец", "Рация" }; },
		.note = [](int) { return QString("мягкий"); },
		.chosen = [] { return voice; },
		.choose = [](int index) { voice = index; },
	});
	const auto sections = std::vector<PageSection>{
		{ "Сообщения", [] { return QString("Удалённые остаются"); }, "pingo-winter-light.jpg", "pingo-winter-dark.jpg", { 0.5, 0.32 }, 60, {
			toggle("Удалённые сообщения", "Остаются в чате с пометкой «удалено»"),
			toggle("Фильтр по словам", "Прячет сообщения с этими словами"),
			{ .title = "Слова", .value = [] { return QString::number(words.size()); }, .list = filter },
		} },
		{ "Приватность", [] { return QString("Призрак частично"); }, "pingo-nature-3.jpg", nullptr, { 0.5, 0.6 }, 130, {
			toggle("Не в сети", "Другие не видят, что вы сейчас в Telegram"),
			toggle("Не прочитано", "Отправитель не узнает, что вы открыли его сообщение"),
			toggle("Не печатаете", "Не видно, что вы пишете или записываете голос"),
			toggle("Истории без следа", "Автор не увидит вас среди зрителей"),
			toggle("Чаты под паролем", "Нажмите на чат правой кнопкой и выберите «Закрыть паролем»"),
		} },
		{ "Оформление", [] { return QString("Пинго и снег"); }, "pingo-nature-1.jpg", nullptr, { 0.42, 0.8 }, 60, {
			toggle("Пинго в чате", "Ходит над строкой сообщения и кидает снежки"),
			{ .title = "Скин Пинго", .value = [] { return QString("Пингвин"); }, .list = voices },
			toggle("Снег в чате", "Мелкий, падает за сообщениями"),
			toggle("Верификация", "Знак у вашего имени, виден только вам"),
			{ .title = "Знак", .value = [] { return QString("Major"); }, .list = voices },
		} },
		{ "Голос", [] { return QString("Алина"); }, "pingo-nature-2.jpg", nullptr, { 0.34, 0.45 }, 110, {
			toggle("Смена голоса", "В голосовых сообщениях"),
			{ .title = "Голос", .value = [] { return QString("Алина"); }, .list = voices },
		} },
		{ "Сохранение", [] { return QString("Всё включено"); }, "pingo-nature-4.jpg", nullptr, { 0.5, 0.5 }, 160, { toggle("Без защиты контента", "Копирование и скачивание там, где это запрещено. Кроме секретных чатов и платных постов") } },
	};
	const auto folder = (argc > 1) ? QString::fromLocal8Bit(argv[1]) : QString();
	if (folder.isEmpty()) {
		auto page = Page(nullptr, look, sections, [] { qApp->quit(); });
		page.resize(1440, 836);
		page.show();
		return app.exec();
	}
	QDir().mkpath(folder);
	const auto shot = [&](const char *name, QSize size, bool dark, int section, int list = -1) {
		auto now = look;
		now.dark = dark;
		auto page = Page(nullptr, now, sections, [] {});
		page.resize(size);
		page.show();
		page.activateWindow();
		page.open(section, false);
		QTest::qWait(600);
		if (list >= 0) {
			QTest::keyClick(&page, Qt::Key_Tab);
			for (auto i = 0; i != list; ++i) {
				QTest::keyClick(&page, Qt::Key_Down);
			}
			QTest::keyClick(&page, Qt::Key_Return);
			QTest::qWait(100);
		}
		page.grab().save(folder + '/' + name + ".png");
	};
	shot("wide", { 1440, 836 }, false, 0);
	shot("dark", { 1440, 836 }, true, 0);
	shot("ghost", { 1440, 836 }, false, 1);
	shot("save", { 1440, 836 }, true, 4);
	shot("huge", { 2560, 1400 }, false, 3);
	shot("mid", { 1000, 680 }, false, 2);
	shot("look", { 1440, 836 }, true, 2);
	shot("small", { 400, 640 }, false, 0);
	shot("small-dark", { 400, 560 }, true, 1);
	shot("words", { 1440, 836 }, false, 0, 2);
	shot("voices", { 1440, 836 }, false, 3, 1);

	// Above the field of a wide chat, with snowballs and without.
	for (const auto throws : { true, false }) {
		auto chat = QImage(1000 * 2, 200 * 2, QImage::Format_ARGB32_Premultiplied);
		chat.setDevicePixelRatio(2.);
		chat.fill(QColor(0x9d, 0xb8, 0x8c));
		auto p = QPainter(&chat);
		p.fillRect(0, 154, 1000, 46, Qt::white);
		auto pet = Pet();
		pet.paint(p, {
			.top = 154.,
			.width = 1000.,
			.scale = 1.2,
			.snow = throws ? 0.8 : 0.,
			.way = 560.,
			.throws = throws,
		}, 0.11 * 74);
		p.end();
		chat.save(folder + (throws ? "/chat.png" : "/chat-calm.png"));
	}

	// The plate in a profile: at the width of the column, and narrow with the mouse over the ID.
	for (const auto dark : { false, true }) {
		auto profile = QImage(392 * 2, 300 * 2, QImage::Format_ARGB32_Premultiplied);
		profile.setDevicePixelRatio(2.);
		profile.fill(dark ? QColor(0x17, 0x21, 0x2b) : QColor(255, 255, 255));
		auto p = QPainter(&profile);
		const auto colors = AccountCard::Look{
			.regular = look.regular,
			.semibold = look.semibold,
			.plate = dark ? QColor(0x20, 0x2b, 0x36) : QColor(0xf1, 0xf1, 0xf1),
			.text = dark ? QColor(0xf5, 0xf5, 0xf5) : QColor(0, 0, 0),
			.secondary = dark ? QColor(0x8a, 0x9b, 0xab) : QColor(0x70, 0x70, 0x70),
			.accent = dark ? QColor(0x6a, 0xb7, 0xf0) : QColor(0x16, 0x8a, 0xcd),
			.over = dark ? QColor(0x2a, 0x37, 0x45) : QColor(0xe3, 0xe3, 0xe3),
		};
		auto card = AccountCard();
		card.setId("5012345678");
		card.setMade({ 2022, 3, false }, QDate(2026, 12, 27));
		card.paint(p, colors, 392., false, false);
		p.translate(0., 100.);
		card.setId("987654321");
		card.setMade({ 2026, 5, true }, QDate(2026, 12, 27));
		card.paint(p, colors, 320., true, true);
		p.translate(0., 100.);
		card.setMade({}, QDate(2026, 12, 27));
		card.paint(p, colors, 392., false, false);
		p.end();
		profile.save(folder + (dark ? "/card-dark.png" : "/card.png"));
	}

	// Snow over both kinds of wallpaper, and how long a frame takes.
	for (const auto dark : { false, true }) {
		auto chat = QImage(1000, 760, QImage::Format_ARGB32_Premultiplied);
		chat.fill(dark ? QColor(0x0e, 0x16, 0x21) : QColor(0xc6, 0xd8, 0xb4));
		auto p = QPainter(&chat);
		auto snow = Flakes();
		snow.setDark(dark);
		auto timer = QElapsedTimer();
		timer.start();
		for (auto i = 0; i != 100; ++i) {
			snow.paint(p, QRectF(0, 0, 1000, 760), 1., 1000. + i, QRect());
		}
		snow.paint(p, QRectF(0, 0, 1000, 760), 1., 12., chat.rect());
		qInfo("%d places", snow.region(QRectF(0, 0, 1000, 760), 1., 12.).rectCount());
		p.end();
		chat.save(folder + (dark ? "/snow-dark.png" : "/snow.png"));
	}

	// Pictures from the user in Pingo's place.
	for (const auto &file : QDir(qEnvironmentVariable("PINGO_SKINS", "-")).entryInfoList(QDir::Files)) {
		const auto figure = SkinFigure(file.filePath());
		SkinPoses(figure, 6.).save(folder + "/skin-" + file.completeBaseName() + ".png");
		Pet::Wear(QPixmap::fromImage(SkinPoses(figure, 4.)));
		auto chat = QImage(1000, 200, QImage::Format_ARGB32_Premultiplied);
		chat.fill(QColor(0x9d, 0xb8, 0x8c));
		auto p = QPainter(&chat);
		p.scale(2., 2.);
		p.fillRect(0, 77, 500, 46, Qt::white);
		auto pet = Pet();
		pet.paint(p, { .top = 77., .width = 500., .scale = 1.2, .snow = 0.8 }, 0.11 * 74);
		p.end();
		chat.save(folder + "/worn-" + file.completeBaseName() + ".png");
		Pet::Wear({});
	}

	// The window about an update, over something of the size of the main window.
	const auto news = NewsText{
		.added = {
			{ "Снег в чате", "Мелкие хлопья падают за сообщениями. Включается в «Оформлении»" },
			{ "Чаты под паролем", "Нажмите на чат правой кнопкой и выберите «Закрыть паролем»" },
			{ "Карточка в профиле", "Видно, сколько лет человек в Telegram. ID копируется одним нажатием" },
		},
		.fixed = {
			{ "Сообщения", { "Удалённые сообщения не пропадают после перезапуска", "Одноразовые фото остаются и после выхода" } },
			{ "Пинго", { "Больше не застывает на одном месте", "Стал немного больше" } },
			{ "Звонки", { "PingoGram не закрывается посреди звонка" } },
		},
	};
	const auto offer = [&](const char *name, QSize window, bool dark, News::Stage stage, double done = 0., const char *words = "") {
		auto now = look;
		now.dark = dark;
		auto behind = QWidget();
		behind.resize(window);
		behind.setStyleSheet(dark ? "background: #0b1119" : "background: #7f8a94");
		auto frame = News(&behind, now, news);
		frame.resize(frame.wanted(window));
		frame.move((window.width() - frame.width()) / 2, (window.height() - frame.height()) / 2);
		frame.setStage(stage, done, QString::fromUtf8(words));
		behind.show();
		behind.activateWindow();
		frame.setFocus();
		QTest::qWait(300);
		if (stage == News::Stage::Offered && !dark) {
			QTest::keyClick(&frame, Qt::Key_Tab);
		}
		behind.grab().save(folder + '/' + name + ".png");
	};
	offer("news", { 1100, 700 }, false, News::Stage::Offered);
	offer("news-dark", { 1100, 700 }, true, News::Stage::Loading, 0.38, "Скачиваю: 34 из 90 МБ");
	offer("news-ready", { 1100, 700 }, false, News::Stage::Ready, 1., "Новая версия на месте. Осталось перезапустить PingoGram.");
	offer("news-failed", { 1100, 700 }, true, News::Stage::Failed, 0., "Не скачалось. Проверьте интернет и попробуйте ещё раз.");
	offer("news-small", { 380, 560 }, false, News::Stage::Offered);
	offer("news-small-dark", { 420, 640 }, true, News::Stage::Loading, 0.6, "Скачиваю: 54 из 90 МБ");

	// The first screen and the card for signing in, with Telegram's own buttons and words drawn roughly.
	const auto welcome = [&](const char *name, QSize window, bool dark, bool named) {
		auto now = look;
		now.dark = dark;
		auto back = QWidget();
		back.resize(window);
		auto view = Welcome(&back, now, dark ? QColor(0x17, 0x21, 0x2b) : QColor(255, 255, 255));
		view.setGeometry(back.rect());
		const auto top = std::max((window.height() - 406) / 2, 76);
		const auto button = QRect((window.width() - 300) / 2, top + 266, 300, 42);
		const auto label = [&](QRect rect, const char *text, const char *style, int size) {
			const auto result = new QLabel(QString::fromUtf8(text), &back);
			auto font = look.semibold;
			font.setPixelSize(size);
			result->setFont(font);
			result->setAlignment(Qt::AlignCenter);
			result->setStyleSheet(style);
			result->setGeometry(rect);
		};
		view.setPlaces(top, button);
		view.setNamed(named, false);
		if (named) {
			label(button, "Продолжить на русском", "background: #ffffff; color: #0b1420; border-radius: 6px", 14);
			label(button.translated(0, 52), "Continue in English", "background: rgba(6, 14, 28, 150); color: #ffffff; border-radius: 6px", 14);
		} else {
			label(QRect(button.x(), top + 40, 300, 30), "Здесь QR-код и номер", dark ? "color: #ffffff" : "color: #000000", 17);
			label(button, "Продолжить", "background: #40a7e3; color: #ffffff; border-radius: 6px", 14);
		}
		back.show();
		back.activateWindow();
		QTest::qWait(300);
		back.grab().save(folder + '/' + name + ".png");
	};
	welcome("welcome", { 1440, 836 }, false, true);
	welcome("welcome-dark", { 1440, 836 }, true, true);
	welcome("welcome-usual", { 800, 576 }, false, true);
	welcome("welcome-small", { 380, 480 }, false, true);
	welcome("welcome-huge", { 2560, 1400 }, false, true);
	welcome("sign-in", { 1440, 836 }, false, false);
	welcome("sign-in-dark", { 1440, 836 }, true, false);
	welcome("sign-in-usual", { 800, 576 }, false, false);

	// By mouse and keys, as the user would.
	auto page = Page(nullptr, look, sections, [] { qInfo("closed"); });
	page.resize(1440, 836);
	page.show();
	page.activateWindow();
	QTest::qWait(100);
	QTest::mouseClick(&page, Qt::LeftButton, {}, { 1100, 400 });
	QTest::qWait(90);
	page.grab().save(folder + "/moving.png");
	QTest::qWait(400);
	page.grab().save(folder + "/moved.png");
	QTest::keyClick(&page, Qt::Key_Escape);
	auto frames = 0;
	auto timer = QElapsedTimer();
	timer.start();
	while (timer.elapsed() < 1000) {
		page.grab();
		++frames;
	}
	qInfo("%d frames a second at most", frames);
}
