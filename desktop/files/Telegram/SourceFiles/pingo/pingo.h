// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

class HistoryItem;

// What PingoGram adds to Telegram Desktop. The decisions are made by the same Rust core as on the phone.
namespace PingoGram {

// The numbers are the core's own, see pingo_switch_get in core/src/ffi.rs.
enum class Switch : uint32 {
	KeepDeleted = 0,
	IgnoreProtected = 7,
	GhostOnline = 11,
	GhostRead = 12,
	GhostTyping = 13,
	GhostStories = 14,
};

[[nodiscard]] bool On(Switch which);
void Set(Switch which, bool on);

// Called when the server says that a message is gone. True: it stays in the chat with a mark.
[[nodiscard]] bool KeepDeleted(not_null<HistoryItem*> item);
// When the message was deleted, 0 if it was not.
[[nodiscard]] TimeId DeletedAt(not_null<const HistoryItem*> item);

// Whether text and media can be copied and saved in a chat that restricts it.
[[nodiscard]] bool AllowsCopying();

} // namespace PingoGram
