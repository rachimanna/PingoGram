// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

class HistoryItem;

namespace Data {
class Story;
} // namespace Data

namespace Ui {
class InputField;
} // namespace Ui

// What PingoGram adds to Telegram Desktop. The decisions are made by the same Rust core as on the phone.
namespace PingoGram {

// The numbers are the core's own, see pingo_switch_get in core/src/ffi.rs.
enum class Switch : uint32 {
	KeepDeleted = 0,
	Filter = 1,
	KeepOnce = 5,
	KeepStories = 6,
	IgnoreProtected = 7,
	ChatPet = 8,
	Verified = 9,
	Voice = 10,
	GhostOnline = 11,
	GhostRead = 12,
	GhostTyping = 13,
	GhostStories = 14,
	Snowballs = 16,
};

[[nodiscard]] bool On(Switch which);
// Main thread only, as everything else that changes something.
[[nodiscard]] rpl::producer<> Changes();
void Set(Switch which, bool on);

// Called when the server says that a message is gone. True: it stays in the chat with a mark.
[[nodiscard]] bool KeepDeleted(not_null<HistoryItem*> item);
// When the message was deleted, 0 if it was not.
[[nodiscard]] TimeId DeletedAt(not_null<const HistoryItem*> item);

// Whether text and media can be copied and saved in a chat that restricts it.
[[nodiscard]] bool AllowsCopying();
// Whether a photo, video or voice that opens once stays after it was opened.
[[nodiscard]] bool KeepsOnce(not_null<const HistoryItem*> item);
// Whether a story can be saved although its author or Telegram would not let it.
[[nodiscard]] bool KeepsStory(not_null<const Data::Story*> story);

// Lists that the user writes.
enum class Words {
	Filter,
	Replies,
};
[[nodiscard]] std::vector<QString> List(Words which);
bool AddTo(Words which, const QString &text);
void RemoveFrom(Words which, int index);

// Whether the filter hides this message. The answer is kept in `known`, which starts with 0 and goes back to 0 when the
// text of the message changes.
[[nodiscard]] bool Hides(not_null<const HistoryItem*> item, uint32 &known);

// Puts the ready answers into the menu of a field for messages.
void AddReplies(not_null<QMenu*> menu, not_null<Ui::InputField*> field);

// The level in the user's own profile, 0 for the real one.
[[nodiscard]] int Level();
void SetLevel(int level);

// The voice of voice messages; the numbers are the core's own.
[[nodiscard]] int Voice();
void SetVoice(int voice);

// Changes the voice while it is recorded. What goes in comes out as long as it was, only a little later.
class VoiceChanger final {
public:
	// Null while the user speaks with their own voice.
	[[nodiscard]] static std::unique_ptr<VoiceChanger> Open(int rate);
	explicit VoiceChanger(void *engine);
	~VoiceChanger();

	[[nodiscard]] QByteArray change(gsl::span<const int16> samples);
	// The recording is over: what was still inside.
	[[nodiscard]] QByteArray finish();
	[[nodiscard]] int taken() const {
		return _taken;
	}

private:
	void pull(QByteArray &to);

	void *_engine = nullptr;
	int _taken = 0;

};

} // namespace PingoGram
