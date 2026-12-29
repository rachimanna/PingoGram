// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo.h"

#include "base/call_delayed.h"
#include "base/unixtime.h"
#include "boxes/abstract_box.h"
#include "core/application.h"
#include "data/data_changes.h"
#include "data/data_media_types.h"
#include "data/data_peer.h"
#include "data/data_session.h"
#include "data/data_story.h"
#include "data/data_user.h"
#include "history/history.h"
#include "history/history_item.h"
#include "main/main_account.h"
#include "main/main_domain.h"
#include "main/main_session.h"
#include "pingo/pingo_kept.h"
#include "pingo/pingo_pet.h"
#include "settings.h"
#include "ui/boxes/confirm_box.h"
#include "ui/style/style_core_scale.h"
#include "ui/text/text_utilities.h"
#include "ui/widgets/fields/input_field.h"

#include "pingo_core.h"

#include <QtCore/QFile>
#include <QtGui/QTextCursor>
#include <QtWidgets/QMenu>

#ifdef Q_OS_WIN
#include <windows.h>
#endif // Q_OS_WIN

namespace PingoGram {
namespace {

constexpr auto kDisappearing = uint32(2);
constexpr auto kAutoDelete = uint32(8);
constexpr auto kNoForwards = uint32(1);
constexpr auto kOneTime = uint32(2);
constexpr auto kSentByMe = uint32(8);
constexpr auto kStoryNoForwards = uint32(2);
constexpr auto kStoryCloseFriends = uint32(4);
constexpr auto kReplyInMenu = 40;
constexpr auto kSayAfter = crl::time(2000);

// Grows with every change of the filter, so answers about messages get old. 0 while it is off.
uint32 FilterNow = 0;
uint32 FilterLast = 0;
bool FilterKnown = false;

[[nodiscard]] rpl::event_stream<> &ChangesStream() {
	static auto result = rpl::event_stream<>();
	return result;
}

// The core lies next to the program as a library of its own: Telegram has Rust code too, and two copies of Rust's
// runtime do not fit into one program. Without the library everything here is switched off.
[[nodiscard]] bool LoadCore() {
#ifdef Q_OS_WIN
	const auto path = QDir::toNativeSeparators(
		cExeDir() + u"pingo_core.dll"_q).toStdWString();
	if (!LoadLibraryExW(path.c_str(), nullptr, 0)) {
		LOG(("Pingo Error: the core is not there, code %1."
			).arg(GetLastError()));
		return false;
	}
#endif // Q_OS_WIN
	return true;
}

[[nodiscard]] ::Pingo *Handle() {
	static const auto result = []() -> ::Pingo* {
		if (!LoadCore()) {
			return nullptr;
		}
		QDir().mkpath(cWorkingDir() + u"tdata"_q);
		const auto path = (cWorkingDir() + u"tdata/pingo"_q).toUtf8();
		auto status = int32_t(0);
		const auto core = pingo_open(path.constData(), &status);
		if (core) {
			LOG(("Pingo: settings opened, status %1.").arg(status));
		} else {
			LOG(("Pingo Error: could not open the settings."));
		}
		return core;
	}();
	return result;
}

void Save() {
	crl::async([core = Handle()] {
		if (!pingo_save(core)) {
			LOG(("Pingo Error: could not save the settings."));
		}
	});
}

struct Place {
	int64_t account = 0;
	int64_t peer = 0;
	int32_t id = 0;
};

[[nodiscard]] Place PlaceOf(not_null<const HistoryItem*> item) {
	const auto history = item->history();
	return {
		.account = int64_t(history->session().userId().bare),
		.peer = int64_t(history->peer->id.value),
		.id = int32_t(item->id.bare),
	};
}

void EachSession(Fn<void(not_null<Main::Session*>)> callback) {
	for (const auto &[index, account] : Core::App().domain().accounts()) {
		if (const auto session = account->maybeSession()) {
			callback(session);
		}
	}
}

void CheckFilter() {
	FilterKnown = true;
	FilterNow = (On(Switch::Filter) && !List(Words::Filter).empty())
		? ++FilterLast
		: 0;
}

void FilterChanged() {
	const auto was = FilterNow;
	CheckFilter();
	if (was || FilterNow) {
		EachSession([](not_null<Main::Session*> session) {
			session->data().pingoFilterChanged();
		});
	}
}

} // namespace

void Start() {
#ifdef Q_OS_MAC
	// For the check of a build. The program that opens again gets this too, so the check takes it away from that one.
	if (qEnvironmentVariableIsSet("PINGO_TRY_RESTART")) {
		base::call_delayed(kSayAfter, [] {
			cSetRestarting(true);
			Core::Quit();
		});
	}
#endif // Q_OS_MAC
	if (Handle()) {
		return;
	}
#ifdef Q_OS_WIN
	const auto lost = !QFile::exists(cExeDir() + u"pingo_core.dll"_q);
#else // Q_OS_WIN
	const auto lost = false; // The program does not even start without it.
#endif // Q_OS_WIN
	const auto text = lost
		? u"Функции PingoGram не работают: рядом с программой нет файла pingo_core.dll. Установите PingoGram заново."_q
		: u"Функции PingoGram не работают: не открылись их настройки. Перезапустите компьютер, а если не поможет, установите PingoGram заново."_q;
	base::call_delayed(kSayAfter, [=] {
		Ui::show(Ui::MakeInformBox(text));
	});
}

bool On(Switch which) {
	const auto core = Handle();
	return core && pingo_switch_get(core, uint32_t(which));
}

rpl::producer<> Changes() {
	return ChangesStream().events();
}

void Set(Switch which, bool on) {
	if (const auto core = Handle()) {
		pingo_switch_set(core, uint32_t(which), on);
		Save();
		if (which == Switch::Filter) {
			FilterChanged();
		} else if (which == Switch::Verified) {
			EachSession([&](not_null<Main::Session*> session) {
				const auto user = session->user();
				user->setFlags(on
					? (user->flags() | UserDataFlag::Verified)
					: (user->flags() & ~UserDataFlag::Verified));
			});
		}
		ChangesStream().fire({});
	}
}

bool KeepDeleted(not_null<HistoryItem*> item) {
	const auto core = Handle();
	if (!core || !item->isRegular() || item->isService()) {
		return false;
	} else if (item->history()->peer->isSelf()) {
		// The user is the only reader there, so what they delete is meant to go.
		return false;
	} else if (DeletedAt(item)) {
		return true;
	}
	const auto media = item->media();
	const auto facts = ((media && media->ttlSeconds()) ? kDisappearing : 0)
		| (item->ttlDestroyAt() ? kAutoDelete : 0);
	if (!pingo_deleted_should_keep(core, facts)) {
		return false;
	}
	const auto place = PlaceOf(item);
	auto old = PingoKey();
	const auto full = pingo_deleted_mark(
		core,
		place.account,
		place.peer,
		0,
		place.id,
		int32_t(base::unixtime::now()),
		&old);
	Save();
	Keep(item, false);
	if (full) {
		// There is no room for the oldest one any more.
		const auto &owner = item->history()->owner();
		const auto peer = PeerId(PeerIdHelper(uint64(old.peer)));
		if (const auto oldest = owner.message(peer, MsgId(old.id))) {
			Forget(oldest);
		}
	}
	item->history()->owner().requestItemViewRefresh(item);
	return true;
}

TimeId DeletedAt(not_null<const HistoryItem*> item) {
	const auto core = item->isRegular() ? Handle() : nullptr;
	if (!core) {
		return 0;
	}
	const auto place = PlaceOf(item);
	return pingo_deleted_time(core, place.account, place.peer, 0, place.id);
}

void Unmark(not_null<Main::Session*> session, PeerId peer, MsgId id) {
	const auto core = Handle();
	if (core && pingo_deleted_forget(
			core,
			int64_t(session->userId().bare),
			int64_t(peer.value),
			0,
			int32_t(id.bare))) {
		Save();
	}
}

bool AllowsCopying() {
	const auto core = Handle();
	return core && pingo_protected_allow(core, kNoForwards);
}

bool KeepsOnce(not_null<const HistoryItem*> item) {
	const auto core = Handle();
	return core && pingo_oneshot_should_keep(
		core,
		kOneTime | (item->out() ? kSentByMe : 0));
}

bool KeepsStory(not_null<const Data::Story*> story) {
	const auto core = Handle();
	const auto friends = (story->privacy() == Data::StoryPrivacy::CloseFriends);
	return core && pingo_stories_allow_capture(
		core,
		kStoryNoForwards | (friends ? kStoryCloseFriends : 0));
}

std::vector<QString> List(Words which) {
	const auto core = Handle();
	if (!core) {
		return {};
	}
	const auto filter = (which == Words::Filter);
	const auto count = filter
		? pingo_filter_count(core)
		: pingo_reply_count(core);
	auto result = std::vector<QString>();
	result.reserve(count);
	for (auto i = size_t(); i != count; ++i) {
		const auto get = [&](uint8_t *to, size_t size) {
			return filter
				? pingo_filter_get(core, i, to, size)
				: pingo_reply_get(core, i, to, size);
		};
		auto bytes = QByteArray(int(get(nullptr, 0)), Qt::Uninitialized);
		get(reinterpret_cast<uint8_t*>(bytes.data()), size_t(bytes.size()));
		result.push_back(QString::fromUtf8(bytes));
	}
	return result;
}

bool AddTo(Words which, const QString &text) {
	const auto core = Handle();
	if (!core) {
		return false;
	}
	const auto bytes = text.toUtf8();
	const auto data = reinterpret_cast<const uint8_t*>(bytes.constData());
	const auto filter = (which == Words::Filter);
	const auto added = filter
		? pingo_filter_add(core, data, bytes.size())
		: pingo_reply_add(core, data, bytes.size());
	if (added) {
		Save();
		if (filter) {
			FilterChanged();
		}
	}
	return added;
}

void RemoveFrom(Words which, int index) {
	const auto core = Handle();
	if (!core || index < 0) {
		return;
	}
	const auto filter = (which == Words::Filter);
	const auto removed = filter
		? pingo_filter_remove(core, index)
		: pingo_reply_remove(core, index);
	if (removed) {
		Save();
		if (filter) {
			FilterChanged();
		}
	}
}

bool Hides(not_null<const HistoryItem*> item, uint32 &known) {
	if (!FilterKnown) {
		CheckFilter();
	}
	if (!FilterNow) {
		known = 0;
		return false;
	} else if ((known >> 1) != FilterNow) {
		const auto hides = [&] {
			if (item->out() || item->isService()) {
				return false;
			}
			const auto bytes = item->originalText().text.toUtf8();
			return !bytes.isEmpty() && pingo_filter_hides(
				Handle(),
				reinterpret_cast<const uint8_t*>(bytes.constData()),
				bytes.size());
		}();
		known = (FilterNow << 1) | (hides ? 1 : 0);
	}
	return known & 1;
}

void AddReplies(not_null<QMenu*> menu, not_null<Ui::InputField*> field) {
	const auto replies = List(Words::Replies);
	if (replies.empty()) {
		return;
	}
	const auto submenu = new QMenu(menu);
	for (const auto &reply : replies) {
		const auto line = reply.simplified();
		const auto text = (line.size() > kReplyInMenu)
			? (line.left(kReplyInMenu) + QChar(0x2026))
			: line;
		submenu->addAction(
			Ui::Text::FixAmpersandInAction(text),
			field,
			[=] { field->textCursor().insertText(reply); });
	}
	const auto action = new QAction(u"Быстрые ответы"_q, menu);
	action->setMenu(submenu);
	menu->addSeparator();
	menu->addAction(action);
}

int Level() {
	const auto core = Handle();
	return core ? int(pingo_level_get(core)) : 0;
}

void SetLevel(int level) {
	if (const auto core = Handle()) {
		pingo_level_set(core, uint32_t(level));
		Save();
		EachSession([](not_null<Main::Session*> session) {
			session->changes().peerUpdated(
				session->user(),
				Data::PeerUpdate::Flag::StarsRating);
		});
	}
}

Seal ShownSeal() {
	const auto core = Handle();
	const auto result = core ? pingo_seal_get(core) : 0;
	return (result <= uint32_t(Seal::Hold)) ? Seal(result) : Seal::Major;
}

void SetSeal(Seal seal) {
	if (const auto core = Handle()) {
		pingo_seal_set(core, uint32_t(seal));
		if (On(Switch::Verified)) {
			Save();
			ChangesStream().fire({});
		} else {
			Set(Switch::Verified, true);
		}
	}
}

QString SealTitle(Seal seal) {
	switch (seal) {
	case Seal::Major: return u"Major"_q;
	case Seal::Pingo: return u"PingoGram"_q;
	case Seal::Check: return u"Галочка"_q;
	case Seal::Hold: return u"Hold"_q;
	}
	Unexpected("Seal in SealTitle.");
}

std::optional<Seal> SealOf(not_null<const PeerData*> peer) {
	if (!peer->isSelf() || !On(Switch::Verified)) {
		return std::nullopt;
	}
	const auto result = ShownSeal();
	return (result != Seal::Check) ? std::make_optional(result) : std::nullopt;
}

void PaintSeal(QPainter &p, Seal seal, const QRect &rect, const QColor &color) {
	struct Ready {
		QSize size;
		QRgb color = 0;
		QPixmap picture;
	};
	static auto All = base::flat_map<Seal, Ready>();
	const auto size = rect.size() * style::DevicePixelRatio();
	auto &ready = All[seal];
	if (ready.size != size || ready.color != color.rgba()) {
		const auto name = (seal == Seal::Major)
			? "pingo-seal-crown.png"
			: (seal == Seal::Hold)
			? "pingo-seal-hold.png"
			: "pingo-seal-pingo.png";
		ready.size = size;
		ready.color = color.rgba();
		ready.picture = Picture(name).scaled(
			size,
			Qt::KeepAspectRatio,
			Qt::SmoothTransformation);
		auto q = QPainter(&ready.picture);
		q.setCompositionMode(QPainter::CompositionMode_SourceIn);
		q.fillRect(ready.picture.rect(), color);
	}
	p.drawPixmap(rect, ready.picture);
}

QString SealNote(not_null<const PeerData*> peer) {
	const auto seal = SealOf(peer);
	return seal
		? u"Этот аккаунт верифицирован организацией «%1»."_q.arg(
			SealTitle(*seal))
		: QString();
}

Month AccountMade(uint64 userId) {
	const auto packed = Handle() ? pingo_account_made(int64_t(userId)) : 0;
	return { .year = packed / 100, .month = packed % 100 };
}

bool ChatCloses(PeerId peer) {
	const auto core = Handle();
	return core && pingo_lock_contains(core, int64_t(peer.value));
}

bool ChatClosed(PeerId peer) {
	const auto core = Handle();
	return core && pingo_lock_is_locked(core, int64_t(peer.value));
}

void SetChatCloses(PeerId peer, bool closes) {
	if (const auto core = Handle()) {
		pingo_lock_set(core, int64_t(peer.value), closes);
		Save();
	}
}

void OpenChats() {
	if (const auto core = Handle()) {
		pingo_lock_unlock(core);
	}
}

void CloseChats() {
	if (const auto core = Handle()) {
		pingo_lock_relock(core);
	}
}

int Voice() {
	const auto core = Handle();
	return core ? int(pingo_voice_get(core)) : 0;
}

void SetVoice(int voice) {
	if (const auto core = Handle()) {
		pingo_voice_set(core, uint32_t(voice));
		Save();
	}
}

std::unique_ptr<VoiceChanger> VoiceChanger::Open(int rate) {
	const auto core = Handle();
	if (!core || !On(Switch::Voice)) {
		return nullptr;
	}
	// The network that some voices have on the phone is not here yet, they do without it.
	const auto engine = pingo_voice_open(
		pingo_voice_get(core),
		pingo_voice_pitch_get(core) / 2.f,
		false,
		double(rate),
		nullptr);
	return engine ? std::make_unique<VoiceChanger>(engine) : nullptr;
}

VoiceChanger::VoiceChanger(void *engine) : _engine(engine) {
}

VoiceChanger::~VoiceChanger() {
	pingo_voice_close(static_cast<PingoVoice*>(_engine));
}

void VoiceChanger::pull(QByteArray &to) {
	auto part = std::array<int16, 4096>();
	while (const auto count = pingo_voice_pull(
			static_cast<PingoVoice*>(_engine),
			part.data(),
			part.size())) {
		to.append(
			reinterpret_cast<const char*>(part.data()),
			count * sizeof(int16));
	}
}

QByteArray VoiceChanger::change(gsl::span<const int16> samples) {
	_taken += samples.size();
	pingo_voice_push(
		static_cast<PingoVoice*>(_engine),
		samples.data(),
		samples.size());
	auto result = QByteArray();
	pull(result);
	return result;
}

QByteArray VoiceChanger::finish() {
	const auto engine = static_cast<PingoVoice*>(_engine);
	pingo_voice_finish(engine);
	pingo_voice_flush(engine);
	auto result = QByteArray();
	pull(result);
	return result;
}

} // namespace PingoGram
