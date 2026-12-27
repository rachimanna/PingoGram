// Shows the settings page with settings that are only kept while it runs. With a folder it takes pictures and leaves.
#include "pingo/pingo_page.h"

#include <QtCore/QDir>
#include <QtGui/QFontDatabase>
#include <QtGui/QPainter>
#include <QtTest/QTest>
#include <QtWidgets/QApplication>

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
		} },
		{ "Оформление", [] { return QString("Пинго и снег"); }, "pingo-nature-1.jpg", nullptr, { 0.42, 0.8 }, 60, { toggle("Пинго в чате", "Ходит над строкой сообщения и кидает снежки") } },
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
