// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

namespace Window {
class SessionController;
} // namespace Window

namespace PingoGram {

// The settings of PingoGram over the whole window. The way back leads to the settings of Telegram.
void ShowSettings(not_null<Window::SessionController*> controller);

// Lets Pingo walk along the lower edge of the messages, which is the upper edge of the field.
void AddChatPet(not_null<QWidget*> scroll);
// Keeps him above the messages and below everything that is raised after this call.
void RaiseChatPet(not_null<QWidget*> chat);

} // namespace PingoGram
