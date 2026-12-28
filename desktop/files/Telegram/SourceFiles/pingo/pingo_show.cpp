// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_show.h"

#include "core/application.h"
#include "core/file_utilities.h"
#include "data/data_changes.h"
#include "data/data_session.h"
#include "data/data_user.h"
#include "main/main_session.h"
#include "mainwindow.h"
#include "media/audio/media_audio_track.h"
#include "pingo/pingo.h"
#include "pingo/pingo_card.h"
#include "pingo/pingo_lock.h"
#include "pingo/pingo_page.h"
#include "pingo/pingo_pet.h"
#include "pingo/pingo_skin.h"
#include "pingo/pingo_snow.h"
#include "pingo/pingo_welcome.h"
#include "settings.h"
#include "ui/effects/animation_value.h"
#include "ui/layers/layer_widget.h"
#include "ui/abstract_button.h"
#include "ui/power_saving.h"
#include "ui/style/style_core_font.h"
#include "ui/style/style_core_scale.h"
#include "ui/toast/toast.h"
#include "window/themes/window_theme.h"
#include "window/window_controller.h"
#include "window/window_session_controller.h"
#include "styles/style_basic.h"

#include <QtCore/QElapsedTimer>
#include <QtCore/QTimer>
#include <QtGui/QClipboard>
#include <QtWidgets/QApplication>

namespace PingoGram {
namespace {

constexpr auto kPetName = "pingo_chat_pet";
constexpr auto kPetFrame = 33;
constexpr auto kPetIdleMs = 40000;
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
constexpr auto kSeals = std::array{
	Seal::Major,
	Seal::Hold,
	Seal::Pingo,
	Seal::Check,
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

// The user's own picture in Pingo's place.
[[nodiscard]] QString SkinPath() {
	return cWorkingDir() + u"tdata/pingo-skin.png"_q;
}

[[nodiscard]] rpl::event_stream<> &SkinChanges() {
	static auto result = rpl::event_stream<>();
	return result;
}

[[nodiscard]] bool HasSkin() {
	static auto known = std::optional<bool>();
	static const auto watching = [] {
		static auto lifetime = rpl::lifetime();
		SkinChanges().events() | rpl::on_next([] {
			known = std::nullopt;
		}, lifetime);
		return true;
	}();
	Q_UNUSED(watching);
	if (!known) {
		known = QFile::exists(SkinPath());
	}
	return *known;
}

// The poses are drawn once, away from the main thread; after that he costs what the penguin does.
void WearSkin() {
	if (!HasSkin()) {
		Pet::Wear({});
		return;
	}
	const auto dot = kPetScale
		* style::Scale() / 100.
		* style::DevicePixelRatio()
		* 1.5;
	crl::async([=, path = SkinPath()] {
		auto poses = SkinPoses(QImage(path), dot);
		crl::on_main([poses = std::move(poses)] {
			Pet::Wear(QPixmap::fromImage(poses));
			SkinChanges().fire({});
		});
	});
}

void ChooseSkin(not_null<Window::SessionController*> controller) {
	const auto weak = base::make_weak(controller);
	const auto tell = [=](const QString &text) {
		if (const auto strong = weak.get()) {
			strong->showToast(text);
		}
	};
	FileDialog::GetOpenPath(
		QPointer<QWidget>(controller->widget().get()),
		u"Картинка вместо Пинго"_q,
		FileDialog::ImagesOrAllFilter(),
		[=](FileDialog::OpenResult &&result) {
			if (result.paths.isEmpty()) {
				return;
			}
			const auto from = result.paths.front();
			crl::async([=, to = SkinPath()] {
				const auto figure = SkinFigure(from);
				const auto saved = !figure.isNull() && figure.save(to, "PNG");
				crl::on_main([=, bad = figure.isNull()] {
					if (saved) {
						SkinChanges().fire({});
						WearSkin();
					} else {
						tell(bad
							? u"Это не картинка или файл повреждён. Выберите другой."_q
							: u"Картинка не сохранилась. Проверьте, есть ли место на диске."_q);
					}
				});
			});
		});
}

[[nodiscard]] PageLook CurrentLook() {
	return {
		.regular = static_cast<const QFont&>(st::normalFont),
		.semibold = static_cast<const QFont&>(st::semiboldFont),
		.scale = style::Scale() / 100.,
		.dark = Window::Theme::IsNightMode(),
		.calm = anim::Disabled(),
	};
}

// Without a controller there is no account: only for trying the page, see MakeWelcome.
[[nodiscard]] std::vector<PageSection> Sections(
		Window::SessionController *controller) {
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
			{
				.title = u"Чаты под паролем"_q,
				.note = u"Нажмите на чат правой кнопкой и выберите «Закрыть паролем»"_q,
				.get = [] { return On(Switch::Lock); },
				.set = [=](bool on) {
					if (controller) {
						SwitchLock(controller, on);
					}
				},
			},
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
			const auto pet = On(Switch::ChatPet);
			return On(Switch::ChatSnow)
				? (pet ? u"Пинго и снег"_q : u"Снег в чате"_q)
				: (pet ? u"Пинго в чате"_q : u"Без Пинго"_q);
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
			{
				.title = u"Скин Пинго"_q,
				.value = [] { return HasSkin() ? u"Ваш"_q : u"Пингвин"_q; },
				.list = std::make_shared<PageList>(PageList{
					.title = u"Скин Пинго"_q,
					.items = [] {
						return std::vector<QString>{
							u"Пингвин"_q,
							HasSkin()
								? u"Ваш, выбрать другую картинку"_q
								: u"Выбрать картинку"_q,
						};
					},
					.note = [](int index) {
						return index
							? u"Лучше всего без фона или на ровном фоне"_q
							: QString();
					},
					.chosen = [] { return HasSkin() ? 1 : 0; },
					.choose = [=](int index) {
						if (index) {
							if (controller) {
								ChooseSkin(controller);
							}
						} else if (HasSkin()) {
							QFile::remove(SkinPath());
							SkinChanges().fire({});
							WearSkin();
						}
					},
				}),
			},
			Toggle(
				Switch::ChatSnow,
				u"Снег в чате"_q,
				u"Мелкий, падает за сообщениями"_q),
			Toggle(
				Switch::Verified,
				u"Верификация"_q,
				u"Знак у вашего имени, виден только вам"_q),
			{
				.title = u"Знак"_q,
				.value = [] { return SealTitle(ShownSeal()); },
				.list = std::make_shared<PageList>(PageList{
					.title = u"Знак"_q,
					.items = [] {
						return kSeals
							| ranges::views::transform(SealTitle)
							| ranges::to_vector;
					},
					.chosen = [] {
						const auto i = ranges::find(kSeals, ShownSeal());
						return int(i - begin(kSeals));
					},
					.choose = [](int index) { SetSeal(kSeals[index]); },
				}),
			},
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
				u"Остаются у вас после просмотра"_q),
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
		Window::SessionController *controller);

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

	Window::SessionController * const _controller;
	std::unique_ptr<Page> _page;

};

SettingsLayer::SettingsLayer(
	QWidget *parent,
	Window::SessionController *controller)
: LayerWidget(parent)
, _controller(controller) {
	create();
	style::PaletteChanged(
	) | rpl::on_next([=] {
		// The page may be the one that asks, so it goes later.
		InvokeQueued(this, [=] { create(); });
	}, lifetime());
	rpl::merge(
		Changes(),
		SkinChanges().events()
	) | rpl::on_next([=] { _page->refresh(); }, lifetime());
}

void SettingsLayer::create() {
	const auto section = _page ? _page->section() : 0;
	const auto focused = _page && _page->isAncestorOf(
		QApplication::focusWidget());
	_page = std::make_unique<Page>(
		this,
		CurrentLook(),
		Sections(_controller),
		crl::guard(this, [=] { leave(); }));
	_page->setGeometry(rect());
	_page->open(section, false);
	_page->show();
	if (focused) {
		_page->setFocus();
	}
}

void SettingsLayer::leave() {
	InvokeQueued(this, [=] {
		if (_controller) {
			_controller->showSettings();
		} else {
			closeLayer();
		}
	});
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
	void inputChanged();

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
	QTimer _idle;
	bool _asleep = false;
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
	_idle.setSingleShot(true);
	_idle.setTimerType(Qt::PreciseTimer);
	connect(&_idle, &QTimer::timeout, this, [this] {
		if (!_on || !isVisible() || _asleep) {
			return;
		}
		const auto delay = _throws ? Pet::finishThrow(time()) : 0.;
		if (delay > 0. && _clock.isValid()) {
			_idle.start(int(delay * 1000.) + 20);
			return;
		}
		_asleep = true;
		tick();
		update();
	});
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
		.asleep = _asleep,
	};
}

void ChatPet::inputChanged() {
	if (!_on || !isVisible()) {
		return;
	}
	_idle.start(kPetIdleMs);
	if (base::take(_asleep)) {
		tick();
		update();
	}
}

double ChatPet::time() const {
	return _walked + (_clock.isValid() ? (_clock.elapsed() / 1000.) : 0.);
}

bool ChatPet::goes() const {
	return _on
		&& !_asleep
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
	if (!_on || !isVisible()) {
		_idle.stop();
		_asleep = false;
	} else if (!_asleep && !_idle.isActive()) {
		_idle.start(kPetIdleMs);
	}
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

// Snow between the wallpaper and the messages. The chat draws it; this only tells what has to be drawn again and when.
// On a computer that is too slow for it the snow lies still.
class ChatSnow final : public QObject {
public:
	explicit ChatSnow(not_null<QWidget*> scroll);

	void paint(QPainter &p, const QRect &clip);

protected:
	bool eventFilter(QObject *object, QEvent *e) override;

private:
	[[nodiscard]] double time() const;
	[[nodiscard]] double scale() const;
	[[nodiscard]] bool goes() const;
	void refresh();
	void tick();
	void drawn(crl::time took);

	const not_null<QWidget*> _scroll;
	const not_null<QWidget*> _chat;
	std::unique_ptr<Flakes> _flakes;
	QTimer _timer;
	QElapsedTimer _clock;
	QElapsedTimer _frame;
	double _fell = 0.; // Before the clock was started.
	QRegion _seen;
	int _slow = 0;
	bool _on = false;
	bool _measuring = false;
	rpl::lifetime _lifetime;

};

constexpr auto kSnowName = "pingo_chat_snow";
constexpr auto kSnowFrame = 42;
constexpr auto kSnowRarely = 84;
// A frame may take this long; after so many longer ones in a row the snow goes slower, and then stops.
constexpr auto kSnowLimit = crl::time(10);
constexpr auto kSnowPatience = 24;

ChatSnow::ChatSnow(not_null<QWidget*> scroll)
: QObject(scroll->parentWidget())
, _scroll(scroll)
, _chat(scroll->parentWidget()) {
	setObjectName(QString::fromLatin1(kSnowName));
	_scroll->installEventFilter(this);
	_chat->installEventFilter(this);
	_timer.setInterval(kSnowFrame);
	connect(&_timer, &QTimer::timeout, this, [=] { tick(); });
	Changes() | rpl::on_next([=] { refresh(); }, _lifetime);
	style::PaletteChanged() | rpl::on_next([=] { refresh(); }, _lifetime);
	refresh();
}

double ChatSnow::time() const {
	// Far from zero, or all would begin at the top.
	return 1000. + _fell + (_clock.isValid() ? (_clock.elapsed() / 1000.) : 0.);
}

double ChatSnow::scale() const {
	return style::Scale() / 100.;
}

bool ChatSnow::goes() const {
	return _on
		&& _scroll->isVisible()
		&& _chat->window()->isActiveWindow()
		&& (_slow < 2 * kSnowPatience)
		&& !anim::Disabled()
		&& !PowerSaving::On(PowerSaving::kChatEffects);
}

void ChatSnow::refresh() {
	const auto on = On(Switch::ChatSnow);
	if (on != _on) {
		_slow = 0;
		_timer.setInterval(kSnowFrame);
	}
	_on = on;
	if (_on) {
		if (!_flakes) {
			_flakes = std::make_unique<Flakes>();
		}
		_flakes->setDark(Window::Theme::IsNightMode());
	} else {
		_flakes = nullptr;
	}
	_chat->update(_scroll->geometry());
	tick();
}

void ChatSnow::tick() {
	if (!goes()) {
		if (_clock.isValid()) {
			_fell = time() - 1000.;
			_clock.invalidate();
		}
		_timer.stop();
		return;
	} else if (!_clock.isValid()) {
		_clock.start();
		_timer.start();
	}
	const auto now = _flakes->region(_scroll->geometry(), scale(), time());
	_measuring = true;
	_chat->update(now.united(base::take(_seen)));
	_seen = now;
}

void ChatSnow::drawn(crl::time took) {
	if (took <= kSnowLimit) {
		_slow = std::max(_slow - 1, 0);
	} else if (++_slow == kSnowPatience) {
		_timer.setInterval(kSnowRarely);
	}
}

void ChatSnow::paint(QPainter &p, const QRect &clip) {
	const auto area = _scroll->geometry();
	if (!_flakes || !_scroll->isVisible() || !area.intersects(clip)) {
		return;
	}
	p.save();
	p.setClipRect(area.intersected(clip));
	_flakes->paint(p, area, scale(), time(), clip);
	p.restore();
}

bool ChatSnow::eventFilter(QObject *object, QEvent *e) {
	const auto type = e->type();
	if (object == _chat) {
		if (type == QEvent::Paint && base::take(_measuring)) {
			// The messages over it are drawn after this, and then what is queued here is called.
			_frame.start();
			InvokeQueued(this, [=] { drawn(_frame.elapsed()); });
		}
	} else if (type == QEvent::ShowToParent
		|| type == QEvent::HideToParent
		|| type == QEvent::Show
		|| type == QEvent::Hide
		|| type == QEvent::WindowActivate
		|| type == QEvent::WindowDeactivate) {
		InvokeQueued(this, [=] { tick(); });
	}
	return QObject::eventFilter(object, e);
}

// The plate in a profile.
class AccountPlate final : public Ui::AbstractButton {
public:
	AccountPlate(not_null<QWidget*> parent, not_null<UserData*> user);

	QString accessibilityName() override {
		return _card.spoken();
	}

protected:
	int resizeGetHeight(int width) override {
		return AccountCard::Height(style::Scale() / 100.);
	}
	void paintEvent(QPaintEvent *e) override;
	void mouseMoveEvent(QMouseEvent *e) override;
	void onStateChanged(State was, StateChangeSource source) override;

private:
	[[nodiscard]] AccountCard::Look look() const;
	void refresh();

	const not_null<UserData*> _user;
	AccountCard _card;
	bool _over = false;

};

AccountPlate::AccountPlate(
	not_null<QWidget*> parent,
	not_null<UserData*> user)
: AbstractButton(parent)
, _user(user) {
	setMouseTracking(true);
	setPointerCursor(false);
	setFocusPolicy(Qt::TabFocus);
	_card.setId(QString::number(peerToUser(user->id).bare));
	setClickedCallback([=] {
		if (_over || hasFocus()) {
			QGuiApplication::clipboard()->setText(
				QString::number(peerToUser(_user->id).bare));
			Ui::Toast::Show(window(), u"ID скопирован"_q);
		}
	});
	user->barSettingsValue() | rpl::on_next([=] {
		refresh();
	}, lifetime());
}

void AccountPlate::refresh() {
	// Telegram itself names the month for people who write first.
	const auto month = _user->registrationMonth();
	const auto year = _user->registrationYear();
	const auto about = AccountMade(peerToUser(_user->id).bare);
	const auto exact = (month && year);
	_card.setMade({
		.year = exact ? year : about.year,
		.month = exact ? month : about.month,
		.exact = exact,
	}, QDate::currentDate());
	update();
}

AccountCard::Look AccountPlate::look() const {
	return {
		.regular = static_cast<const QFont&>(st::normalFont),
		.semibold = static_cast<const QFont&>(st::semiboldFont),
		.scale = style::Scale() / 100.,
		.plate = st::windowBgOver->c,
		.text = st::windowBoldFg->c,
		.secondary = st::windowSubTextFg->c,
		.accent = st::windowActiveTextFg->c,
		.over = st::windowBgRipple->c,
	};
}

void AccountPlate::paintEvent(QPaintEvent *e) {
	auto p = QPainter(this);
	_card.paint(p, look(), width(), _over, hasFocus());
}

void AccountPlate::mouseMoveEvent(QMouseEvent *e) {
	const auto over = _card.button(look(), width()).contains(e->pos());
	if (_over != over) {
		_over = over;
		setPointerCursor(over);
		update();
	}
	AbstractButton::mouseMoveEvent(e);
}

void AccountPlate::onStateChanged(State was, StateChangeSource source) {
	if (!isOver()) {
		_over = false;
	}
	update();
}

[[nodiscard]] ChatSnow *SnowOf(not_null<QWidget*> chat) {
	return static_cast<ChatSnow*>(chat->findChild<QObject*>(
		QString::fromLatin1(kSnowName),
		Qt::FindDirectChildrenOnly));
}

} // namespace

object_ptr<Ui::RpWidget> MakeAccountCard(
		not_null<QWidget*> parent,
		not_null<UserData*> user) {
	return object_ptr<AccountPlate>(parent, user);
}

void PaintChatSnow(QPainter &p, not_null<QWidget*> chat, const QRect &clip) {
	if (const auto snow = SnowOf(chat)) {
		snow->paint(p, clip);
	}
}

not_null<Welcome*> MakeWelcome(
		not_null<Ui::RpWidget*> parent,
		not_null<Window::Controller*> controller) {
	const auto result = Ui::CreateChild<Welcome>(
		parent.get(),
		CurrentLook(),
		st::windowBg->c);
	result->show();
	style::PaletteChanged() | rpl::on_next([=] {
		result->setLook(CurrentLook(), st::windowBg->c);
	}, parent->lifetime());

	// The build presses the switches this way: it has no account to come to them otherwise.
	if (qEnvironmentVariableIsSet("PINGO_TRY_SETTINGS")) {
		InvokeQueued(parent, [=] {
			controller->widget()->showSpecialLayer(
				object_ptr<SettingsLayer>(nullptr, nullptr),
				anim::type::normal);
		});
	}
	return result;
}

void ShowSettings(not_null<Window::SessionController*> controller) {
	controller->showSpecialLayer(
		object_ptr<SettingsLayer>(nullptr, controller.get()),
		anim::type::normal);
}

void AddChatPet(not_null<QWidget*> scroll) {
	static const auto worn = [] {
		WearSkin();
		return true;
	}();
	Q_UNUSED(worn);
	new ChatSnow(scroll);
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

void ChatInputChanged(QWidget *field) {
	for (auto parent = field; parent; parent = parent->parentWidget()) {
		const auto pet = parent->findChild<QWidget*>(
			QString::fromLatin1(kPetName),
			Qt::FindDirectChildrenOnly);
		if (pet) {
			static_cast<ChatPet*>(pet)->inputChanged();
			return;
		}
	}
}

} // namespace PingoGram
