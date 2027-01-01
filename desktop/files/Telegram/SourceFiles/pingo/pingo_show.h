// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

namespace Window {
class Controller;
class SessionController;
} // namespace Window

namespace Ui {
class RpWidget;
} // namespace Ui

class UserData;

namespace PingoGram {

class Welcome;

// The photos behind the first screen and signing in.
[[nodiscard]] not_null<Welcome*> MakeWelcome(
	not_null<Ui::RpWidget*> parent,
	not_null<Window::Controller*> controller);

// The settings of PingoGram over the whole window. The way back leads to the settings of Telegram.
void ShowSettings(not_null<Window::SessionController*> controller);

// Lets Pingo walk along the lower edge of the messages, which is the upper edge of the field, and the snow fall behind
// them.
void AddChatPet(not_null<QWidget*> scroll);
void ChatInputChanged(QWidget *field);
// Keeps him above the messages and below everything that is raised after this call.
void RaiseChatPet(not_null<QWidget*> chat);
// Draws the snow over the wallpaper; the messages come on top of it.
void PaintChatSnow(QPainter &p, not_null<QWidget*> chat, const QRect &clip);

// How long somebody has been in Telegram and their ID, for the top of a profile.
[[nodiscard]] object_ptr<Ui::RpWidget> MakeAccountCard(
	not_null<QWidget*> parent,
	not_null<UserData*> user);

} // namespace PingoGram
