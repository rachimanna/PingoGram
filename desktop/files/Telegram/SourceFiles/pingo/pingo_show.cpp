// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_show.h"

#include "core/application.h"
#include "media/audio/media_audio_track.h"
#include "pingo/pingo.h"
#include "pingo/pingo_page.h"
#include "pingo/pingo_pet.h"
#include "ui/effects/animation_value.h"
#include "ui/layers/layer_widget.h"
#include "ui/power_saving.h"
#include "ui/style/style_core_font.h"
#include "ui/style/style_core_scale.h"
#include "window/themes/window_theme.h"
#include "window/window_session_controller.h"
#include "styles/style_basic.h"

#include <QtCore/QElapsedTimer>
#include <QtCore/QTimer>
#include <QtWidgets/QApplication>

namespace PingoGram {
namespace {

constexpr auto kPetName = "pingo_chat_pet";
constexpr auto kPetFrame = 33;
// A little larger than on the phone: the screen is farther away.
constexpr auto kPetScale = 1.2;
// On a wide window he keeps to the middle, or his feet would slide.
constexpr auto kPetWay = 560.;

struct VoiceName {
	const char *name;
	const char *note;
};
// In the order of the core's numbers.
constexpr auto kVoices = std::array{
	VoiceName{ "Алина", "мягкий" },
	VoiceName{ "Вера", "низкий" },
	VoiceName{ "Соня", "звонкий" },
	VoiceName{ "Максим", "ровный" },
	VoiceName{ "Борис", "бас" },
	VoiceName{ "Тимур", "молодой" },
	VoiceName{ "Малыш", "тонкий" },
	VoiceName{ "Бабушка", "с дрожью" },
	VoiceName{ "Дедушка", "неторопливый" },
	VoiceName{ "Гелий", "как из шарика" },
	VoiceName{ "Монстр", "рычит" },
	VoiceName{ "Демон", "два голоса сразу" },
	VoiceName{ "Робот", "на одной ноте" },
	VoiceName{ "Пришелец", "плавает" },
	VoiceName{ "Рация", "с помехами" },
	VoiceName{ "Аниме", "звонкая девочка" },
};
constexpr auto kLevels = std::array{ 0, 1, 5, 10, 20, 30, 40, 50 };

[[nodiscard]] QString VoiceTitle(int index) {
	return (index >= 0 && index < int(kVoices.size()))
		? QString::fromUtf8(kVoices[index].name)
		: QString();
}

[[nodiscard]] QString LevelTitle(int level) {
	return level ? QString::number(level) : u"Настоящий"_q;
}

[[nodiscard]] PageRow Toggle(
		Switch which,
		const QString &title,
		const QString &note) {
	return {
		.title = title,
		.note = note,
		.get = [=] { return On(which); },
		.set = [=](bool on) { Set(which, on); },
	};
}

[[nodiscard]] PageRow WordsRow(
		Words which,
		const QString &title,
		const QString &hint,
		const QString &empty) {
	return {
		.title = title,
		.value = [=] { return QString::number(List(which).size()); },
		.list = std::make_shared<PageList>(PageList{
			.title = title,
			.empty = empty,
			.items = [=] { return List(which); },
			.hint = hint,
			.add = [=](const QString &text) { return AddTo(which, text); },
			.remove = [=](int index) { RemoveFrom(which, index); },
		}),
	};
}

[[nodiscard]] int OnAmong(std::initializer_list<Switch> list) {
	return int(ranges::count_if(list, On));
}

// Plays how a voice sounds. One at a time.
class Sample final {
public:
	void play(int voice) {
		auto file = QFile(u":/gui/pingo/pingo-voice-%1.mp3"_q.arg(voice));
		if (!file.open(QIODevice::ReadOnly)) {
			return;
		}
		const auto data = file.readAll();
		_track = Media::Audio::Current().createTrack();
		_track->fillFromData(bytes::make_vector(data));
		_track->playOnce();
	}

private:
	std::unique_ptr<Media::Audio::Track> _track;

};

[[nodiscard]] std::vector<PageSection> Sections() {
	auto result = std::vector<PageSection>();
	result.push_back({
		.title = u"Сообщения"_q,
		.summary = [] {
			return On(Switch::KeepDeleted)
				? u"Удалённые остаются"_q
				: u"Удалённые пропадают"_q;
		},
		.photo = "pingo-winter-light.jpg",
		.night = "pingo-winter-dark.jpg",
		.focus = { 0.5, 0.32 },
		.shade = 60,
		.rows = {
			Toggle(
				Switch::KeepDeleted,
				u"Удалённые сообщения"_q,
				u"Остаются в чате с пометкой «удалено»"_q),
			Toggle(
				Switch::Filter,
				u"Фильтр по словам"_q,
				u"Прячет сообщения с этими словами"_q),
			WordsRow(
				Words::Filter,
				u"Слова"_q,
				u"Слово или фраза"_q,
				u"Пока пусто. Напишите слово, и сообщения с ним спрячутся."_q),
			WordsRow(
				Words::Replies,
				u"Быстрые ответы"_q,
				u"Новый ответ"_q,
				u"Пока пусто. Готовые ответы появятся в меню строки сообщения, оно открывается правой кнопкой."_q),
		},
	});
	result.push_back({
		.title = u"Приватность"_q,
		.summary = [] {
			const auto on = OnAmong({
				Switch::GhostOnline,
				Switch::GhostRead,
				Switch::GhostTyping,
				Switch::GhostStories,
			});
			return (on == 4)
				? u"Призрак включён"_q
				: on
				? u"Призрак частично"_q
				: u"Призрак выключен"_q;
		},
		.photo = "pingo-nature-3.jpg",
		.focus = { 0.5, 0.6 },
		.shade = 130,
		.rows = {
			Toggle(
				Switch::GhostOnline,
				u"Не в сети"_q,
				u"Другие не видят, что вы сейчас в Telegram"_q),
			Toggle(
				Switch::GhostRead,
				u"Не прочитано"_q,
				u"Отправитель не узнает, что вы открыли сообщение"_q),
			Toggle(
				Switch::GhostTyping,
				u"Не печатаете"_q,
				u"Не видно, что вы пишете или записываете голос"_q),
			Toggle(
				Switch::GhostStories,
				u"Истории без следа"_q,
				u"Автор не увидит вас среди зрителей"_q),
		},
	});
	auto snowballs = Toggle(
		Switch::Snowballs,
		u"Снежки Пинго"_q,
		u"Собирает снег и кидает его"_q);
	snowballs.enabled = [] { return On(Switch::ChatPet); };
	result.push_back({
		.title = u"Оформление"_q,
		.summary = [] {
			return On(Switch::ChatPet) ? u"Пинго в чате"_q : u"Без Пинго"_q;
		},
		.photo = "pingo-nature-1.jpg",
		.focus = { 0.42, 0.8 },
		.shade = 60,
		.rows = {
			Toggle(
				Switch::ChatPet,
				u"Пинго в чате"_q,
				u"Ходит над строкой сообщения"_q),
			std::move(snowballs),
			Toggle(
				Switch::Verified,
				u"Галочка в профиле"_q,
				u"Видна только вам"_q),
			{
				.title = u"Уровень профиля"_q,
				.value = [] { return LevelTitle(Level()); },
				.list = std::make_shared<PageList>(PageList{
					.title = u"Уровень профиля"_q,
					.items = [] {
						return kLevels
							| ranges::views::transform(LevelTitle)
							| ranges::to_vector;
					},
					.chosen = [] {
						const auto i = ranges::find(kLevels, Level());
						return (i == end(kLevels))
							? -1
							: int(i - begin(kLevels));
					},
					.choose = [](int index) { SetLevel(kLevels[index]); },
				}),
			},
		},
	});
	const auto sample = std::make_shared<Sample>();
	result.push_back({
		.title = u"Голос"_q,
		.summary = [] {
			return On(Switch::Voice) ? VoiceTitle(Voice()) : u"Ваш голос"_q;
		},
		.photo = "pingo-nature-2.jpg",
		.focus = { 0.34, 0.45 },
		.shade = 110,
		.rows = {
			Toggle(
				Switch::Voice,
				u"Смена голоса"_q,
				u"В голосовых сообщениях"_q),
			{
				.title = u"Голос"_q,
				.value = [] { return VoiceTitle(Voice()); },
				.list = std::make_shared<PageList>(PageList{
					.title = u"Голос"_q,
					.items = [] {
						return ranges::views::ints(0, int(kVoices.size()))
							| ranges::views::transform(VoiceTitle)
							| ranges::to_vector;
					},
					.note = [](int index) {
						return QString::fromUtf8(kVoices[index].note);
					},
					.chosen = [] { return Voice(); },
					.choose = [=](int index) {
						SetVoice(index);
						sample->play(index);
					},
				}),
			},
		},
	});
	result.push_back({
		.title = u"Сохранение"_q,
		.summary = [] {
			const auto on = OnAmong({
				Switch::KeepOnce,
				Switch::KeepStories,
				Switch::IgnoreProtected,
			});
			return (on == 3)
				? u"Всё включено"_q
				: on
				? u"Включено %1 из 3"_q.arg(on)
				: u"Выключено"_q;
		},
		.photo = "pingo-nature-4.jpg",
		.focus = { 0.5, 0.5 },
		.shade = 160,
		.rows = {
			Toggle(
				Switch::KeepOnce,
				u"Одноразовые медиа"_q,
				u"Остаются у вас после просмотра, пока программа открыта"_q),
			Toggle(
				Switch::KeepStories,
				u"Истории без ограничений"_q,
				u"Можно сохранять. Кроме историй для близких друзей"_q),
			Toggle(
				Switch::IgnoreProtected,
				u"Без защиты контента"_q,
				u"Копирование и скачивание там, где это запрещено. Кроме секретных чатов и платных постов"_q),
		},
	});
	return result;
}

class SettingsLayer final : public Ui::LayerWidget {
public:
	SettingsLayer(
		QWidget *parent,
		not_null<Window::SessionController*> controller);

	void parentResized() override;
	bool closeByOutsideClick() const override {
		return false;
	}
	bool closeByBackButton() override;

protected:
	void doSetInnerFocus() override;
	void resizeEvent(QResizeEvent *e) override;

private:
	void create();
	void leave();

	const not_null<Window::SessionController*> _controller;
	std::unique_ptr<Page> _page;

};

SettingsLayer::SettingsLayer(
	QWidget *parent,
	not_null<Window::SessionController*> controller)
: LayerWidget(parent)
, _controller(controller) {
	create();
	style::PaletteChanged(
	) | rpl::on_next([=] {
		// The page may be the one that asks, so it goes later.
		InvokeQueued(this, [=] { create(); });
	}, lifetime());
}

void SettingsLayer::create() {
	auto look = PageLook{
		.regular = static_cast<const QFont&>(st::normalFont),
		.semibold = static_cast<const QFont&>(st::semiboldFont),
		.scale = style::Scale() / 100.,
		.dark = Window::Theme::IsNightMode(),
		.calm = anim::Disabled(),
	};
	const auto section = _page ? _page->section() : 0;
	const auto focused = _page && _page->isAncestorOf(
		QApplication::focusWidget());
	_page = std::make_unique<Page>(
		this,
		std::move(look),
		Sections(),
		crl::guard(this, [=] { leave(); }));
	_page->setGeometry(rect());
	_page->open(section, false);
	_page->show();
	if (focused) {
		_page->setFocus();
	}
}

void SettingsLayer::leave() {
	InvokeQueued(this, [=] { _controller->showSettings(); });
}

void SettingsLayer::parentResized() {
	setGeometry(parentWidget()->rect());
}

bool SettingsLayer::closeByBackButton() {
	if (!_page->back()) {
		leave();
	}
	return true;
}

void SettingsLayer::doSetInnerFocus() {
	_page->setFocus();
}

void SettingsLayer::resizeEvent(QResizeEvent *e) {
	_page->setGeometry(rect());
	LayerWidget::resizeEvent(e);
}

// Everything he does is drawn over the messages, so only what moves is drawn again, and only while someone looks.
class ChatPet final : public QWidget {
public:
	explicit ChatPet(not_null<QWidget*> scroll);

protected:
	bool eventFilter(QObject *object, QEvent *e) override;
	bool event(QEvent *e) override;
	void paintEvent(QPaintEvent *e) override;

private:
	[[nodiscard]] Pet::Edge edge() const;
	[[nodiscard]] double time() const;
	[[nodiscard]] bool goes() const;
	void refresh();
	void place();
	void tick();

	const not_null<QWidget*> _scroll;
	Pet _pet;
	QTimer _timer;
	QElapsedTimer _clock;
	double _walked = 0.; // Before the clock was started.
	QRect _drawn;
	bool _on = false;
	bool _throws = false;
	rpl::lifetime _lifetime;

};

ChatPet::ChatPet(not_null<QWidget*> scroll)
: QWidget(scroll->parentWidget())
, _scroll(scroll) {
	setObjectName(QString::fromLatin1(kPetName));
	setAttribute(Qt::WA_TransparentForMouseEvents);
	setFocusPolicy(Qt::NoFocus);
	_scroll->installEventFilter(this);
	_timer.setInterval(kPetFrame);
	connect(&_timer, &QTimer::timeout, this, [=] { tick(); });
	Changes() | rpl::on_next([=] { refresh(); }, _lifetime);
	refresh();
}

Pet::Edge ChatPet::edge() const {
	const auto scale = style::Scale() / 100.;
	const auto snow = _throws ? (0.8 * scale) : 0.;
	return {
		.top = height() - 13. * snow,
		.width = double(width()),
		.scale = kPetScale * scale,
		.snow = snow,
		.way = kPetWay * scale,
		.throws = _throws,
	};
}

double ChatPet::time() const {
	return _walked + (_clock.isValid() ? (_clock.elapsed() / 1000.) : 0.);
}

bool ChatPet::goes() const {
	return _on
		&& isVisible()
		&& window()->isActiveWindow()
		&& !anim::Disabled()
		&& !PowerSaving::On(PowerSaving::kChatEffects);
}

void ChatPet::refresh() {
	_on = On(Switch::ChatPet);
	_throws = On(Switch::Snowballs);
	place();
	update();
}

void ChatPet::place() {
	setVisible(_on && !_scroll->isHidden());
	if (_on) {
		auto now = edge();
		now.width = _scroll->width();
		const auto above = int(std::ceil(Pet::Height(now)));
		const auto below = int(std::ceil(13. * now.snow));
		setGeometry(
			_scroll->x(),
			_scroll->y() + _scroll->height() - above,
			_scroll->width(),
			above + below);
	}
	tick();
}

void ChatPet::tick() {
	if (!goes()) {
		if (_clock.isValid()) {
			_walked = time();
			_clock.invalidate();
		}
		_timer.stop();
		return;
	} else if (!_clock.isValid()) {
		_clock.start();
		_timer.start();
	}
	const auto now = _pet.bounds(edge(), time()).toAlignedRect();
	update(now.united(base::take(_drawn)));
	_drawn = now;
}

bool ChatPet::eventFilter(QObject *object, QEvent *e) {
	const auto type = e->type();
	if (type == QEvent::Resize
		|| type == QEvent::Move
		|| type == QEvent::ShowToParent
		|| type == QEvent::HideToParent) {
		place();
	}
	return QWidget::eventFilter(object, e);
}

bool ChatPet::event(QEvent *e) {
	const auto type = e->type();
	const auto result = QWidget::event(e);
	if (type == QEvent::Show
		|| type == QEvent::Hide
		|| type == QEvent::WindowActivate
		|| type == QEvent::WindowDeactivate) {
		tick();
	}
	return result;
}

void ChatPet::paintEvent(QPaintEvent *e) {
	if (_on) {
		auto p = QPainter(this);
		_pet.paint(p, edge(), time());
	}
}

} // namespace

void ShowSettings(not_null<Window::SessionController*> controller) {
	controller->showSpecialLayer(
		object_ptr<SettingsLayer>(nullptr, controller),
		anim::type::normal);
}

void AddChatPet(not_null<QWidget*> scroll) {
	new ChatPet(scroll);
}

void RaiseChatPet(not_null<QWidget*> chat) {
	const auto pet = chat->findChild<QWidget*>(
		QString::fromLatin1(kPetName),
		Qt::FindDirectChildrenOnly);
	if (pet) {
		pet->raise();
	}
}

} // namespace PingoGram
