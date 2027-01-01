// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

class PeerData;

namespace Window {
class SessionController;
} // namespace Window

namespace PingoGram {

// Chats under a password. One password opens all of them, and they close again five minutes after the user has left
// the program. Windows Hello or Touch ID works in its place where the computer has it.

// Whether the chat waits for the password. If it does, asks for it and calls `then` when it was right. `quiet` is for
// a chat that was not opened by the user: it stays closed without a question.
[[nodiscard]] bool HoldsChat(
	not_null<Window::SessionController*> controller,
	PeerId peer,
	bool quiet,
	Fn<void()> then);

// Whether it is closed right now, and whether it is one of those that close.
[[nodiscard]] bool IsClosed(PeerId peer);
[[nodiscard]] bool IsUnderPassword(PeerId peer);

// Puts the chat under the password or takes it away from there.
void ToggleLock(
	not_null<Window::SessionController*> controller,
	not_null<PeerData*> peer);

// The switch in the settings. Off needs the password, otherwise it would open everything.
void SwitchLock(not_null<Window::SessionController*> controller, bool on);

} // namespace PingoGram
