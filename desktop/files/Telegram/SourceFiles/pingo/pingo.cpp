// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo.h"

#include "base/unixtime.h"
#include "data/data_media_types.h"
#include "data/data_peer.h"
#include "data/data_session.h"
#include "history/history.h"
#include "history/history_item.h"
#include "main/main_session.h"
#include "settings.h"

#include "pingo_core.h"

#ifdef Q_OS_WIN
#include <windows.h>
#endif // Q_OS_WIN

namespace PingoGram {
namespace {

constexpr auto kDisappearing = uint32(2);
constexpr auto kAutoDelete = uint32(8);
constexpr auto kNoForwards = uint32(1);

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
		LOG(("Pingo: settings opened, status %1.").arg(status));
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

} // namespace

bool On(Switch which) {
	const auto core = Handle();
	return core && pingo_switch_get(core, uint32_t(which));
}

void Set(Switch which, bool on) {
	if (const auto core = Handle()) {
		pingo_switch_set(core, uint32_t(which), on);
		Save();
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
	[[maybe_unused]] const auto full = pingo_deleted_mark(
		core,
		place.account,
		place.peer,
		0,
		place.id,
		int32_t(base::unixtime::now()),
		&old);
	Save();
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

bool AllowsCopying() {
	const auto core = Handle();
	return core && pingo_protected_allow(core, kNoForwards);
}

} // namespace PingoGram
