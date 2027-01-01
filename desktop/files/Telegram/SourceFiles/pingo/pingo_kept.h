// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

class History;
class HistoryItem;

namespace PingoGram {

// Telegram Desktop keeps no messages on the disk, it asks the server for them again. What the server does not have any
// more is kept here: the message as the server once sent it, who wrote it, and its picture or file. The files lie in
// the folder of the account and are encrypted with its key.

// The server sent this message. Its bytes are remembered while it is in memory.
void Seen(not_null<const HistoryItem*> item, const MTPMessage &message);
void Gone(not_null<const HistoryItem*> item);

// Writes the message down, so it is there after a restart. `once` is for media that opened once.
void Keep(not_null<HistoryItem*> item, bool once);
[[nodiscard]] bool IsKept(not_null<const HistoryItem*> item);

// Lets go of what the user deletes themselves.
void Forget(not_null<const HistoryItem*> item);
void ForgetAll(not_null<History*> history, TimeId from = 0, TimeId till = 0);

// The messages that came from the server together with the kept ones that belong between them. `up` tells whether they
// go before the loaded messages or after them.
[[nodiscard]] QVector<MTPMessage> WithKept(
	not_null<History*> history,
	const QVector<MTPMessage> &slice,
	bool up);

} // namespace PingoGram
