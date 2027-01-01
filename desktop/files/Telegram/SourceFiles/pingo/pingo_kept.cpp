// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_kept.h"

#include "api/api_text_entities.h"
#include "base/timer.h"
#include "core/file_location.h"
#include "core/version.h"
#include "data/data_document.h"
#include "data/data_document_media.h"
#include "data/data_file_origin.h"
#include "data/data_media_types.h"
#include "data/data_peer.h"
#include "data/data_photo.h"
#include "data/data_photo_media.h"
#include "data/data_session.h"
#include "data/data_types.h"
#include "data/data_user.h"
#include "history/history.h"
#include "history/history_item.h"
#include "history/history_item_components.h"
#include "main/main_account.h"
#include "main/main_session.h"
#include "pingo/pingo.h"
#include "storage/cache/storage_cache_database.h"
#include "storage/details/storage_file_utilities.h"
#include "storage/file_download.h"
#include "storage/serialize_peer.h"
#include "storage/storage_account.h"

#include <QtCore/QDir>
#include <QtCore/QFile>
#include <array>
#include <unordered_map>

namespace PingoGram {
namespace {

constexpr auto kVersion = qint32(1);
constexpr auto kSaveDelay = crl::time(1000);
// Larger files stay only if the user had downloaded them.
constexpr auto kMaxFile = 50 * int64(1024 * 1024);

struct Record {
	QByteArray message; // As the server sent it.
	qint32 layer = 0; // The version of the server's language it is in.
	std::vector<QByteArray> peers; // Everyone it names.
	TimeId date = 0;
	bool once = false;

	// Its picture or file: either in a file of ours that goes to the cache under this key, or on the disk as it is.
	quint64 mediaId = 0;
	Storage::Cache::Key key;
	qint32 tag = 0;
	QString path;

	// For a version that does not understand the bytes any more.
	QString text;
	quint64 from = 0;
	bool out = false;
};

using Chat = base::flat_map<MsgId, Record>;

[[nodiscard]] QByteArray Pack(const MTPMessage &message) {
	auto buffer = mtpBuffer();
	message.write(buffer);
	return QByteArray(
		reinterpret_cast<const char*>(buffer.constData()),
		buffer.size() * sizeof(mtpPrime));
}

// What the server's language calls differently now, but only because something was added that old messages don't have:
// for them the new name is enough.
struct Renamed {
	qint32 layer = 0; // The first one with the new name.
	mtpTypeId was = 0;
	mtpTypeId now = 0;
};
constexpr auto kRenamed = std::array{
	Renamed{ 239, 0x7600b9d3, mtpc_message },
	Renamed{ 239, 0x43c57c48, mtpc_documentAttributeVideo },
	Renamed{ 239, 0x87214192, mtpc_starGiftUnique },
};

[[nodiscard]] std::optional<MTPMessage> Unpack(const Record &record) {
	const auto &bytes = record.message;
	auto buffer = mtpBuffer(bytes.size() / sizeof(mtpPrime));
	memcpy(buffer.data(), bytes.constData(), buffer.size() * sizeof(mtpPrime));
	for (const auto &renamed : kRenamed) {
		if (record.layer < renamed.layer) {
			ranges::replace(
				buffer,
				mtpPrime(renamed.was),
				mtpPrime(renamed.now));
		}
	}
	auto from = buffer.constData();
	const auto end = from + buffer.size();
	auto result = MTPMessage();
	return (!buffer.isEmpty() && result.read(from, end))
		? std::make_optional(std::move(result))
		: std::nullopt;
}

// A message that the user wrote here never came from the server as a whole.
[[nodiscard]] std::optional<MTPMessage> Rebuild(
		not_null<const HistoryItem*> item) {
	if (item->media() || item->originalText().empty()) {
		return std::nullopt;
	}
	using Flag = MTPDmessage::Flag;
	const auto &text = item->originalText();
	return MTP_message(
		MTP_flags(Flag::f_from_id
			| Flag::f_entities
			| (item->out() ? Flag::f_out : Flag(0))
			| (item->isPost() ? Flag::f_post : Flag(0))),
		MTP_int(item->id),
		peerToMTP(item->from()->id),
		MTPint(), // from_boosts_applied
		MTPstring(), // from_rank
		peerToMTP(item->history()->peer->id),
		MTPPeer(), // saved_peer_id
		MTPMessageFwdHeader(),
		MTPlong(), // via_bot_id
		MTPlong(), // via_business_bot_id
		MTPPeer(), // guestchat_via_from
		MTPMessageReplyHeader(),
		MTP_int(item->date()),
		MTP_string(text.text),
		MTPVector<MTPTranscriptionTimestamp>(),
		MTPMessageMedia(),
		MTPReplyMarkup(),
		Api::EntitiesToMTP(&item->history()->session(), text.entities),
		MTPint(), // views
		MTPint(), // forwards
		MTPMessageReplies(),
		MTPint(), // edit_date
		MTPstring(), // post_author
		MTPlong(), // grouped_id
		MTPMessageReactions(),
		MTPVector<MTPRestrictionReason>(),
		MTPint(), // ttl_period
		MTPint(), // quick_reply_shortcut_id
		MTPlong(), // effect
		MTPFactCheck(),
		MTPint(), // report_delivery_until_date
		MTPlong(), // paid_message_stars
		MTPSuggestedPost(),
		MTPint(), // schedule_repeat_period
		MTPstring(), // summary_from_language
		MTPRichMessage());
}

class Keeper final {
public:
	explicit Keeper(not_null<Main::Session*> session);
	~Keeper();

	void seen(not_null<const HistoryItem*> item, const MTPMessage &message) {
		_seen[item] = Pack(message);
	}
	void gone(not_null<const HistoryItem*> item) {
		_seen.erase(item);
	}
	void keep(not_null<HistoryItem*> item, bool once);
	[[nodiscard]] bool has(not_null<const HistoryItem*> item);
	void forget(PeerId peer, MsgId id);
	void forgetAll(PeerId peer, TimeId from, TimeId till);
	[[nodiscard]] QVector<MTPMessage> with(
		not_null<History*> history,
		const QVector<MTPMessage> &slice,
		bool up);

private:
	// A picture or a file that is still on its way.
	struct Waiting {
		PeerId peer = 0;
		MsgId id = 0;
		std::shared_ptr<Data::PhotoMedia> photo;
		std::shared_ptr<Data::DocumentMedia> document;
	};

	[[nodiscard]] QString folder() const;
	[[nodiscard]] QString nameOf(PeerId peer) const;
	[[nodiscard]] QString mediaName(quint64 id) const;
	[[nodiscard]] Chat &chat(PeerId peer);
	[[nodiscard]] QByteArray read(const QString &name) const;
	bool write(const QString &name, const QByteArray &bytes, bool sync = false) const;
	bool decode(const QByteArray &bytes, Chat &result) const;
	void collectUnused();
	void remove(const Record &record) const;

	void addMedia(not_null<HistoryItem*> item, Record &record);
	void checkWaiting();
	[[nodiscard]] bool finished(const Waiting &waiting);
	void changed(PeerId peer);
	void save();
	void prepare(const Record &record);

	const not_null<Main::Session*> _session;
	base::flat_set<QString> _onDisk; // When the program started.
	std::unordered_map<const HistoryItem*, QByteArray> _seen;
	base::flat_map<PeerId, Chat> _chats;
	base::flat_set<PeerId> _changed;
	std::unordered_map<quint64, int> _references;
	std::vector<Record> _unused;
	bool _indexed = false;
	bool _complete = true;
	base::flat_set<PeerId> _unreadable;
	std::vector<Waiting> _waiting;
	base::Timer _saveTimer;
	rpl::lifetime _waitingLifetime;

};

[[nodiscard]] auto &Keepers() {
	static auto result = base::flat_map<
		const Main::Session*,
		std::unique_ptr<Keeper>>();
	return result;
}

[[nodiscard]] Keeper *Existing(const Main::Session *session) {
	auto &all = Keepers();
	const auto i = all.find(session);
	return (i != end(all)) ? i->second.get() : nullptr;
}

[[nodiscard]] Keeper &For(not_null<Main::Session*> session) {
	if (const auto already = Existing(session)) {
		return *already;
	}
	const auto result = Keepers().emplace(
		session.get(),
		std::make_unique<Keeper>(session)).first->second.get();
	session->lifetime().add([=] { Keepers().remove(session.get()); });
	return *result;
}

Keeper::Keeper(not_null<Main::Session*> session)
: _session(session)
, _saveTimer([=] { save(); }) {
	QDir().mkpath(folder());
	for (const auto &name : QDir(folder()).entryList(QDir::Files)) {
		_onDisk.emplace(name.chopped(1));
	}
}

Keeper::~Keeper() {
	save();
}

QString Keeper::folder() const {
	return _session->account().local().basePath() + u"pingo/"_q;
}

QString Keeper::nameOf(PeerId peer) const {
	return u"chat"_q + QString::number(peer.value, 16);
}

QString Keeper::mediaName(quint64 id) const {
	return u"media"_q + QString::number(id, 16);
}

QByteArray Keeper::read(const QString &name) const {
	const auto key = _session->account().local().peekLegacyLocalKey();
	auto file = Storage::details::FileReadDescriptor();
	auto result = QByteArray();
	if (key
		&& Storage::details::ReadEncryptedFile(file, name, folder(), key)) {
		file.stream >> result;
	}
	return result;
}

bool Keeper::write(const QString &name, const QByteArray &bytes, bool sync) const {
	const auto key = _session->account().local().peekLegacyLocalKey();
	if (!key) {
		return false;
	}
	auto data = Storage::details::EncryptedDescriptor(
		sizeof(quint32) + bytes.size());
	data.stream << bytes;
	auto file = Storage::details::FileWriteDescriptor(name, folder(), sync);
	file.writeEncrypted(data, key);
	return file.finish();
}

void Keeper::remove(const Record &record) const {
	if (record.mediaId && record.path.isEmpty()) {
		// Telegram writes a file under one of these endings.
		for (const auto ending : { 's', '0', '1' }) {
			QFile::remove(folder() + mediaName(record.mediaId) + ending);
		}
	} else if (record.path.startsWith(folder())) {
		QFile::remove(record.path);
	}
}

Chat &Keeper::chat(PeerId peer) {
	const auto i = _chats.find(peer);
	if (i != end(_chats)) {
		return i->second;
	}
	auto &result = _chats.emplace(peer, Chat()).first->second;
	const auto name = nameOf(peer);
	if (_onDisk.contains(name)) {
		if (!decode(read(name), result)) {
			_unreadable.emplace(peer);
			_complete = false;
		}
		if (!_indexed) {
			for (const auto &entry : result) {
				if (entry.second.mediaId) {
					++_references[entry.second.mediaId];
				}
			}
			_onDisk.erase(_onDisk.find(name));
		}
	}
	return result;
}

bool Keeper::decode(const QByteArray &bytes, Chat &result) const {
	if (bytes.isEmpty()) {
		return false;
	}
	auto stream = QDataStream(bytes);
	stream.setVersion(QDataStream::Qt_5_1);
	auto version = qint32(), count = qint32();
	stream >> version >> count;
	if (version != kVersion || count < 0 || stream.status() != QDataStream::Ok) {
		LOG(("Pingo Error: kept messages of version %1.").arg(version));
		return false;
	}
	for (auto left = count; left > 0; --left) {
		auto id = qint64();
		auto record = Record();
		auto date = qint32(), once = qint32(), out = qint32();
		auto peers = qint32();
		auto high = quint64(), low = quint64();
		stream
			>> id
			>> record.message
			>> record.layer
			>> date
			>> once
			>> record.mediaId
			>> high
			>> low
			>> record.tag
			>> record.path
			>> record.text
			>> record.from
			>> out
			>> peers;
		for (; peers > 0 && stream.status() == QDataStream::Ok; --peers) {
			auto one = QByteArray();
			stream >> one;
			record.peers.push_back(std::move(one));
		}
		if (stream.status() != QDataStream::Ok) {
			LOG(("Pingo Error: kept messages are cut short."));
			return false;
		}
		record.date = date;
		record.once = (once != 0);
		record.out = (out != 0);
		record.key = { high, low };
		result.emplace(MsgId(id), std::move(record));
	}
	return int(result.size()) == count;
}

void Keeper::collectUnused() {
	if (_unused.empty() || !_changed.empty()) {
		return;
	}
	// Include unopened chats once, without retaining their message bodies.
	if (!_indexed) {
		for (const auto &name : _onDisk) {
			if (!name.startsWith(u"chat"_q)) {
				continue;
			}
			auto records = Chat();
			if (!decode(read(name), records)) {
				_complete = false;
				break;
			}
			for (const auto &entry : records) {
				if (entry.second.mediaId) {
					++_references[entry.second.mediaId];
				}
			}
		}
		_indexed = true;
	}
	// An unreadable chat may still own the file.
	if (_complete) {
		for (const auto &record : _unused) {
			if (!_references.count(record.mediaId)) {
				remove(record);
			}
		}
	}
	_unused.clear();
}

void Keeper::changed(PeerId peer) {
	_changed.emplace(peer);
	if (!_saveTimer.isActive()) {
		_saveTimer.callOnce(kSaveDelay);
	}
}

void Keeper::save() {
	_saveTimer.cancel();
	for (const auto &peer : base::take(_changed)) {
		const auto &list = chat(peer);
		if (_unreadable.contains(peer)) {
			LOG(("Pingo Error: refusing to overwrite an unreadable chat."));
			continue;
		}
		auto bytes = QByteArray();
		auto stream = QDataStream(&bytes, QIODevice::WriteOnly);
		stream.setVersion(QDataStream::Qt_5_1);
		stream << kVersion << qint32(list.size());
		for (const auto &[id, record] : list) {
			stream
				<< qint64(id.bare)
				<< record.message
				<< record.layer
				<< qint32(record.date)
				<< qint32(record.once ? 1 : 0)
				<< record.mediaId
				<< quint64(record.key.high)
				<< quint64(record.key.low)
				<< record.tag
				<< record.path
				<< record.text
				<< record.from
				<< qint32(record.out ? 1 : 0)
				<< qint32(record.peers.size());
			for (const auto &one : record.peers) {
				stream << one;
			}
		}
		if (stream.status() != QDataStream::Ok || !write(nameOf(peer), bytes, true)) {
			LOG(("Pingo Error: chat write failed, retrying."));
			_changed.emplace(peer);
		}
	}
	if (!_changed.empty()) {
		_saveTimer.callOnce(5 * kSaveDelay);
	} else {
		collectUnused();
	}
}

void Keeper::keep(not_null<HistoryItem*> item, bool once) {
	const auto peer = item->history()->peer->id;
	auto &list = chat(peer);
	if (list.contains(item->id)) {
		return;
	}
	auto record = Record{
		.layer = qint32(MTP::details::kCurrentLayer),
		.date = item->date(),
		.once = once,
		.text = item->originalText().text,
		.from = quint64(SerializePeerId(item->from()->id)),
		.out = item->out(),
	};
	if (const auto i = _seen.find(item); i != end(_seen)) {
		record.message = i->second;
	} else if (const auto built = Rebuild(item)) {
		record.message = Pack(*built);
	} else {
		return;
	}
	const auto addPeer = [&](PeerData *one) {
		if (!one) {
			return;
		}
		auto bytes = QByteArray();
		auto stream = QDataStream(&bytes, QIODevice::WriteOnly);
		stream.setVersion(QDataStream::Qt_5_1);
		Serialize::writePeer(stream, one);
		record.peers.push_back(std::move(bytes));
	};
	addPeer(item->from());
	if (const auto forwarded = item->Get<HistoryMessageForwarded>()) {
		addPeer(forwarded->originalSender);
	}
	if (const auto via = item->Get<HistoryMessageVia>()) {
		addPeer(via->bot);
	}
	auto &added = list.emplace(item->id, std::move(record)).first->second;
	addMedia(item, added);
	if (added.mediaId) {
		++_references[added.mediaId];
	}
	changed(peer);
}

void Keeper::addMedia(not_null<HistoryItem*> item, Record &record) {
	const auto media = item->media();
	if (!media || media->webpage()) {
		return;
	}
	const auto origin = Data::FileOrigin(item->fullId());
	auto waiting = Waiting{ item->history()->peer->id, item->id };
	if (const auto photo = media->photo()) {
		constexpr auto kLarge = Data::PhotoSize::Large;
		record.mediaId = photo->id;
		record.key = photo->location(kLarge).file().cacheKey();
		record.tag = Data::kImageCacheTag;
		waiting.photo = photo->createMediaView();
		if (!waiting.photo->loaded()) {
			photo->load(kLarge, origin);
		}
	} else if (const auto document = media->document()) {
		if (document->sticker()) {
			// The server gives stickers to everyone.
			return;
		}
		record.mediaId = document->id;
		waiting.document = document->createMediaView();
		if (document->saveToCache()
			&& document->size < Storage::kMaxFileInMemory) {
			record.key = document->cacheKey();
			record.tag = document->cacheTag();
			if (!waiting.document->loaded()) {
				document->save(origin, QString());
			}
		} else if (const auto path = document->filepath(true)
			; !path.isEmpty()) {
			record.path = path;
			return;
		} else if (document->size > kMaxFile) {
			record.mediaId = 0;
			return;
		} else {
			record.path = folder()
				+ u"file"_q
				+ QString::number(document->id, 16);
			document->save(origin, record.path);
		}
	} else {
		return;
	}
	if (!finished(waiting)) {
		_waiting.push_back(std::move(waiting));
		if (_waiting.size() == 1) {
			_session->downloaderTaskFinished(
			) | rpl::on_next([=] {
				checkWaiting();
			}, _waitingLifetime);
		}
	}
}

// Whether there is nothing to wait for any more: the file is here, or it will not come.
bool Keeper::finished(const Waiting &waiting) {
	const auto i = _chats.find(waiting.peer);
	if (i == end(_chats)) {
		return true;
	}
	const auto j = i->second.find(waiting.id);
	if (j == end(i->second)) {
		return true;
	}
	auto &record = j->second;
	const auto put = [&](const QByteArray &bytes) {
		if (!bytes.isEmpty()) {
			write(mediaName(record.mediaId), bytes);
		}
		return true;
	};
	if (const auto &view = waiting.photo) {
		constexpr auto kLarge = Data::PhotoSize::Large;
		return view->loaded()
			? put(view->imageBytes(kLarge))
			: !view->owner()->loading(kLarge);
	}
	const auto &view = waiting.document;
	if (!record.path.isEmpty()) {
		return !view->owner()->loading();
	}
	return view->loaded()
		? put(view->bytes())
		: !view->owner()->loading();
}

void Keeper::checkWaiting() {
	_waiting.erase(ranges::remove_if(_waiting, [&](const Waiting &one) {
		return finished(one);
	}), end(_waiting));
	if (_waiting.empty()) {
		// This is called from inside of what it stops.
		crl::on_main(_session, [=] {
			if (_waiting.empty()) {
				_waitingLifetime.destroy();
			}
		});
	}
}

bool Keeper::has(not_null<const HistoryItem*> item) {
	return chat(item->history()->peer->id).contains(item->id);
}

void Keeper::forget(PeerId peer, MsgId id) {
	auto &list = chat(peer);
	const auto i = list.find(id);
	if (i != end(list)) {
		if (const auto media = i->second.mediaId) {
			const auto ref = _references.find(media);
			if (ref != _references.end() && --ref->second == 0) {
				_references.erase(ref);
				auto file = Record();
				file.mediaId = media;
				file.path = i->second.path;
				_unused.push_back(std::move(file));
			}
		}
		list.erase(i);
		changed(peer);
		Unmark(_session, peer, id);
	}
}

void Keeper::forgetAll(PeerId peer, TimeId from, TimeId till) {
	auto &list = chat(peer);
	auto ids = std::vector<MsgId>();
	for (const auto &[id, record] : list) {
		if (record.date >= from && (!till || record.date <= till)) {
			ids.push_back(id);
		}
	}
	for (const auto &id : ids) {
		forget(peer, id);
	}
}

// Everything a message needs before it is made: names and the picture.
void Keeper::prepare(const Record &record) {
	for (const auto &bytes : record.peers) {
		auto stream = QDataStream(bytes);
		stream.setVersion(QDataStream::Qt_5_1);
		[[maybe_unused]] const auto peer = Serialize::readPeer(
			_session,
			AppVersion,
			stream);
	}
	if (!record.mediaId) {
		return;
	} else if (!record.path.isEmpty()) {
		if (QFile::exists(record.path)) {
			_session->data().document(record.mediaId)->setLocation(
				Core::FileLocation(record.path));
		}
	} else if (record.key) {
		if (auto bytes = read(mediaName(record.mediaId)); !bytes.isEmpty()) {
			_session->data().cache().putIfEmpty(
				record.key,
				Storage::Cache::Database::TaggedValue(
					std::move(bytes),
					uint8(record.tag)));
		}
	}
}

QVector<MTPMessage> Keeper::with(
		not_null<History*> history,
		const QVector<MTPMessage> &slice,
		bool up) {
	const auto peer = history->peer->id;
	const auto &list = chat(peer);
	if (list.empty()) {
		return slice;
	}
	constexpr auto kNone = std::numeric_limits<int64>::max();
	auto least = kNone, most = int64(0);
	for (const auto &message : slice) {
		const auto id = IdFromMessage(message).bare;
		least = std::min(least, id);
		most = std::max(most, id);
	}
	const auto loadedLeast = history->minMsgId().bare;
	const auto loadedMost = history->maxMsgId().bare;
	const auto last = history->lastMessage();
	const auto reachesEnd = slice.isEmpty()
		|| (last && last->isRegular() && last->id.bare <= most);

	// Both ends belong to the range.
	const auto from = !up
		? (loadedMost ? (loadedMost + 1) : 0)
		: slice.isEmpty()
		? 0
		: least;
	const auto till = up
		? (loadedLeast
			? (loadedLeast - 1)
			: reachesEnd
			? kNone
			: most)
		: reachesEnd
		? kNone
		: most;

	auto result = base::flat_map<int64, MTPMessage, std::greater<>>();
	for (const auto &message : slice) {
		result.emplace(IdFromMessage(message).bare, message);
	}
	for (const auto &[id, record] : list) {
		if (id.bare < from || id.bare > till) {
			continue;
		}
		const auto already = result.contains(id.bare);
		if (already && !record.once) {
			// It was not deleted after all.
			continue;
		}
		auto message = Unpack(record);
		if (!message) {
			LOG(("Pingo Error: a kept message of layer %1 can't be read."
				).arg(record.layer));
			continue;
		}
		if (!history->owner().message(peer, id)) {
			prepare(record);
		}
		result[id.bare] = std::move(*message);
	}
	auto sorted = QVector<MTPMessage>();
	sorted.reserve(result.size());
	for (const auto &[id, message] : result) {
		sorted.push_back(message);
	}
	return sorted;
}

} // namespace

void Seen(not_null<const HistoryItem*> item, const MTPMessage &message) {
	if (message.type() == mtpc_message
		&& item->isRegular()
		&& (On(Switch::KeepDeleted) || On(Switch::KeepOnce))) {
		auto &keeper = For(&item->history()->session());
		if (!keeper.has(item)) {
			keeper.seen(item, message);
		}
	}
}

void Gone(not_null<const HistoryItem*> item) {
	if (const auto keeper = Existing(&item->history()->session())) {
		keeper->gone(item);
	}
}

void Keep(not_null<HistoryItem*> item, bool once) {
	For(&item->history()->session()).keep(item, once);
}

bool IsKept(not_null<const HistoryItem*> item) {
	return item->isRegular()
		&& For(&item->history()->session()).has(item);
}

void Forget(not_null<const HistoryItem*> item) {
	For(&item->history()->session()).forget(
		item->history()->peer->id,
		item->id);
}

void ForgetAll(not_null<History*> history, TimeId from, TimeId till) {
	For(&history->session()).forgetAll(history->peer->id, from, till);
}

QVector<MTPMessage> WithKept(
		not_null<History*> history,
		const QVector<MTPMessage> &slice,
		bool up) {
	return For(&history->session()).with(history, slice, up);
}

} // namespace PingoGram
