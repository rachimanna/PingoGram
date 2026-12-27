#!/usr/bin/env python3
"""Puts PingoGram onto the sources of Telegram Desktop.

Usage: apply.py <tdesktop folder>
Every edit names the text it replaces and how many times it is there, so a new Telegram version cannot break one silently.
"""
import pathlib
import shutil
import sys

HERE = pathlib.Path(__file__).resolve().parent
SRC = "Telegram/SourceFiles/"
INCLUDE = '#include "pingo/pingo.h"\n'
SHOW = '#include "pingo/pingo_show.h"\n'


def include(path, after, ours=INCLUDE):
    return (path, f'#include "{after}"\n', f'#include "{after}"\n{ours}', 1)


EDITS = [
    # --- Our files and the core.
    ("Telegram/CMakeLists.txt", "    tray.cpp\n", "    pingo/pingo.cpp\n    pingo/pingo.h\n    pingo/pingo_page.cpp\n    pingo/pingo_page.h\n    pingo/pingo_pet.cpp\n    pingo/pingo_pet.h\n    pingo/pingo_show.cpp\n    pingo/pingo_show.h\n    tray.cpp\n", 1),
    ("Telegram/CMakeLists.txt", "    qrc/emoji_1.qrc\n", "    qrc/pingo.qrc\n    qrc/emoji_1.qrc\n", 1),
    ("Telegram/CMakeLists.txt", "target_include_directories(Telegram PRIVATE ${src_loc})\n", """target_include_directories(Telegram PRIVATE ${src_loc} ${PINGO_CORE}/include)
if (WIN32)
    target_link_libraries(Telegram PRIVATE ${PINGO_CORE}/pingo_core.dll.lib)
    target_link_options(Telegram PRIVATE /DELAYLOAD:pingo_core.dll)
endif()
""", 1),

    # --- Its own name, folder and place in the taskbar: it lives next to the official program.
    (SRC + "core/version.h", "{53F49750-6209-4FBF-9CA8-7A333C87D1ED}", "{6E1B0C5A-7D0B-4C43-9B0E-2F5C2D6B7A11}", 1),
    (SRC + "core/version.h", '"Telegram Win (Unofficial)"_cs', '"PingoGram Old"_cs', 1),
    (SRC + "core/version.h", '"Telegram Desktop"_cs', '"PingoGram"_cs', 1),
    (SRC + "core/version.h", 'AppFile = "Telegram"_cs', 'AppFile = "PingoGram"_cs', 1),
    (SRC + "core/launcher.cpp", 'u"TelegramDesktop"_q', 'u"PingoGram"_q', 1),
    (SRC + "platform/win/windows_app_user_model_id.cpp", 'L"Telegram.TelegramDesktop";', 'L"PingoGram.Desktop";', 1),
    ("Telegram/Resources/winrc/Telegram.rc", '"Telegram FZ-LLC"', '"PingoGram"', 1),
    ("Telegram/Resources/winrc/Telegram.rc", '"Telegram Desktop"', '"PingoGram"', 2),

    # --- Deleted messages stay, with a word in front of the time.
    include(SRC + "data/data_session.cpp", "data/data_session.h"),
    (SRC + "data/data_session.cpp", "		if (list && i != list->end()) {\n			const auto history = i->second->history();\n", "		if (list && i != list->end()) {\n			if (PingoGram::KeepDeleted(i->second)) {\n				continue;\n			}\n			const auto history = i->second->history();\n", 1),
    (SRC + "data/data_session.cpp", "		if (const auto item = nonChannelMessage(messageId.v)) {\n			const auto history = item->history();\n			toDestroy", "		if (const auto item = nonChannelMessage(messageId.v)) {\n			if (PingoGram::KeepDeleted(item)) {\n				continue;\n			}\n			const auto history = item->history();\n			toDestroy", 1),
    (SRC + "history/view/history_view_bottom_info.h", "			FullDate       = 0x4000,\n", "			FullDate       = 0x4000,\n			PingoDeleted   = 0x8000,\n", 1),
    include(SRC + "history/view/history_view_bottom_info.cpp", "history/view/history_view_bottom_info.h"),
    (SRC + "history/view/history_view_bottom_info.cpp", "	if (IsAnchoredEphemeral(item)) {\n", "	if (PingoGram::DeletedAt(item)) {\n		result.flags |= Flag::PingoDeleted;\n	}\n	if (IsAnchoredEphemeral(item)) {\n", 1),
    (SRC + "history/view/history_view_bottom_info.cpp", "	const auto date = editedPrimary\n		? FormatEditedDate(_data.date, _data.editedDate)\n		: edited + (", "	const auto deleted = (_data.flags & Data::Flag::PingoDeleted)\n		? u\"удалено \"_q\n		: QString();\n	const auto date = deleted + (editedPrimary\n		? FormatEditedDate(_data.date, _data.editedDate)\n		: edited + (", 1),
    (SRC + "history/view/history_view_bottom_info.cpp", "		: QLocale().toString(_data.date.time(), QLocale::ShortFormat));\n	const auto afterAuthor", "		: QLocale().toString(_data.date.time(), QLocale::ShortFormat)));\n	const auto afterAuthor", 1),

    # --- Ghost mode: what the server is not told. Chats and stories still count as read on this computer.
    include(SRC + "api/api_updates.cpp", "api/api_updates.h"),
    (SRC + "api/api_updates.cpp", "	auto ms = crl::now();\n	if (isOnline != _lastWasOnline\n", """	auto ms = crl::now();
	if (PingoGram::On(PingoGram::Switch::GhostOnline) && !Core::Quitting()) {
		// Sending a message makes the server show the user online, so it is told otherwise again and again.
		constexpr auto kEach = crl::time(10000);
		if (_lastWasOnline || (isOnline && _lastSetOnline + kEach <= ms)) {
			api().request(base::take(_onlineRequest)).cancel();
			_lastWasOnline = false;
			_lastSetOnline = ms;
			_onlineRequest = api().request(MTPaccount_UpdateStatus(
				MTP_bool(true)
			)).send();
		}
		_onlineTimer.callOnce(isOnline
			? std::min(crl::time(updateIn), kEach)
			: crl::time(updateIn));
		return;
	}
	if (isOnline != _lastWasOnline
""", 1),
    include(SRC + "api/api_send_progress.cpp", "api/api_send_progress.h"),
    (SRC + "api/api_send_progress.cpp", "bool SendProgressManager::skipRequest(const Key &key) const {\n", "bool SendProgressManager::skipRequest(const Key &key) const {\n	if (key.type != SendProgressType::Speaking\n		&& PingoGram::On(PingoGram::Switch::GhostTyping)) {\n		return true;\n	}\n", 1),
    include(SRC + "data/data_histories.cpp", "data/data_histories.h"),
    (SRC + "data/data_histories.cpp", "	Expects(state.willReadTill > state.sentReadTill);\n\n", "	Expects(state.willReadTill > state.sentReadTill);\n\n	if (PingoGram::On(PingoGram::Switch::GhostRead)) {\n		state.willReadTill = 0;\n		state.willReadWhen = 0;\n		return;\n	}\n", 1),
    include(SRC + "data/data_replies_list.cpp", "data/data_replies_list.h"),
    (SRC + "data/data_replies_list.cpp", "		_readRequestTimer.cancel();\n	}\n	const auto api = &_history->session().api();\n", "		_readRequestTimer.cancel();\n	}\n	if (PingoGram::On(PingoGram::Switch::GhostRead)) {\n		return;\n	}\n	const auto api = &_history->session().api();\n", 1),
    include(SRC + "data/data_saved_sublist.cpp", "data/data_saved_sublist.h"),
    (SRC + "data/data_saved_sublist.cpp", "	const auto parentChat = _parent->parentChat();\n	if (!parentChat) {\n		return;\n	}\n	if (_readRequestTimer.isActive()) {\n		_readRequestTimer.cancel();\n	}\n", "	const auto parentChat = _parent->parentChat();\n	if (!parentChat) {\n		return;\n	}\n	if (_readRequestTimer.isActive()) {\n		_readRequestTimer.cancel();\n	}\n	if (PingoGram::On(PingoGram::Switch::GhostRead)) {\n		return;\n	}\n", 1),
    include(SRC + "apiwrap.cpp", "apiwrap.h"),
    (SRC + "apiwrap.cpp", "			markedIds.push_back(MTP_int(item->id));\n		}\n	}\n	if (!markedIds.isEmpty()) {\n", "			markedIds.push_back(MTP_int(item->id));\n		}\n	}\n	if (PingoGram::On(PingoGram::Switch::GhostRead)) {\n		return;\n	}\n	if (!markedIds.isEmpty()) {\n", 1),
    (SRC + "apiwrap.cpp", "	if (!item->markContentsRead(true) || !item->isRegular()) {\n		return;\n	}\n", "	if (!item->markContentsRead(true)\n		|| !item->isRegular()\n		|| PingoGram::On(PingoGram::Switch::GhostRead)) {\n		return;\n	}\n", 1),
    include(SRC + "data/data_stories.cpp", "data/data_stories.h"),
    (SRC + "data/data_stories.cpp", "void Stories::sendMarkAsReadRequests() {\n	_markReadTimer.cancel();\n", "void Stories::sendMarkAsReadRequests() {\n	_markReadTimer.cancel();\n	if (PingoGram::On(PingoGram::Switch::GhostStories)) {\n		_markReadPending.clear();\n		return;\n	}\n", 1),
    (SRC + "data/data_stories.cpp", "void Stories::sendIncrementViewsRequests() {\n	if (_incrementViewsPending.empty()) {\n		return;\n	}\n", "void Stories::sendIncrementViewsRequests() {\n	if (_incrementViewsPending.empty()) {\n		return;\n	} else if (PingoGram::On(PingoGram::Switch::GhostStories)) {\n		_incrementViewsPending.clear();\n		return;\n	}\n", 1),

    # --- Chats that restrict saving. Forwarding stays off: the server refuses it.
    include(SRC + "history/history_item.cpp", "history/history_item.h"),
    (SRC + "history/history_item.cpp", "bool HistoryItem::forbidsSaving() const {\n	if (forbidsForward()) {\n", "bool HistoryItem::forbidsSaving() const {\n	if (forbidsForward() && !PingoGram::AllowsCopying()) {\n", 1),
    (SRC + "history/history_item.cpp", "	return !forbidsSaving()\n		&& _history->peer->allowsForwarding()\n", "	return !forbidsSaving()\n		&& (_history->peer->allowsForwarding() || PingoGram::AllowsCopying())\n", 1),
    include(SRC + "history/history_inner_widget.cpp", "history/history_inner_widget.h"),
    (SRC + "history/history_inner_widget.cpp", "	return !_peer->allowsForwarding() || (item && item->forbidsForward());\n", "	return !PingoGram::AllowsCopying()\n		&& (!_peer->allowsForwarding() || (item && item->forbidsForward()));\n", 1),
    (SRC + "history/history_inner_widget.cpp", "bool HistoryInner::hasCopyRestrictionForSelected() const {\n", "bool HistoryInner::hasCopyRestrictionForSelected() const {\n	if (PingoGram::AllowsCopying()) {\n		return false;\n	}\n", 1),
    include(SRC + "history/view/history_view_list_widget.cpp", "history/view/history_view_list_widget.h"),
    (SRC + "history/view/history_view_list_widget.cpp", "	return (peer->allowsForwarding() && (!item || !item->forbidsForward()))\n", "	return (PingoGram::AllowsCopying()\n		|| (peer->allowsForwarding() && (!item || !item->forbidsForward())))\n", 1),
    (SRC + "history/view/history_view_list_widget.cpp", "bool ListWidget::hasCopyRestrictionForSelected() const {\n", "bool ListWidget::hasCopyRestrictionForSelected() const {\n	if (PingoGram::AllowsCopying()) {\n		return false;\n	}\n", 1),
    include(SRC + "media/view/media_view_overlay_protection.cpp", "media/view/media_view_overlay_widget.h"),
    (SRC + "media/view/media_view_overlay_protection.cpp", "	return (_history && !_history->peer->allowsForwarding())\n", "	return (_history\n			&& !_history->peer->allowsForwarding()\n			&& !PingoGram::AllowsCopying())\n", 1),
    include(SRC + "media/view/media_view_overlay_widget.cpp", "media/view/media_view_overlay_widget.h"),
    (SRC + "media/view/media_view_overlay_widget.cpp", "	return (_history && !_history->peer->allowsForwarding())\n		|| (_message && _message->forbidsSaving())\n", "	return (_history\n			&& !_history->peer->allowsForwarding()\n			&& !PingoGram::AllowsCopying())\n		|| (_message && _message->forbidsSaving())\n", 1),
    # --- What lasts once, and stories.
    (SRC + "history/history_item.cpp", "	} else if (_media && _media->ttlSeconds()) {\n		return true;\n", "	} else if (_media\n		&& _media->ttlSeconds()\n		&& !PingoGram::KeepsOnce(this)) {\n		return true;\n", 1),
    (SRC + "history/history_item.cpp", "	unarmMediaDestroy();\n	const auto wasServiceMessage = _isServiceMessage;\n", "	unarmMediaDestroy();\n	if (PingoGram::KeepsOnce(this)) {\n		if (const auto selfdestruct = Get<HistoryServiceSelfDestruct>()) {\n			selfdestruct->destructAt = TimeId();\n		}\n		return;\n	}\n	const auto wasServiceMessage = _isServiceMessage;\n", 1),
    include(SRC + "data/data_story.cpp", "data/data_story.h"),
    (SRC + "data/data_story.cpp", "	return !forbidsForward() || _peer->isSelf();\n", "	return !forbidsForward()\n		|| _peer->isSelf()\n		|| PingoGram::KeepsStory(this);\n", 1),
    (SRC + "data/data_story.cpp", "	return _peer->isSelf()\n		|| (canDownloadIfPremium()", "	return _peer->isSelf()\n		|| PingoGram::KeepsStory(this)\n		|| (canDownloadIfPremium()", 1),
    (SRC + "media/view/media_view_overlay_protection.cpp", "		return story->forbidsForward();\n", "		return story->forbidsForward() && !PingoGram::KeepsStory(story);\n", 1),

    # --- The word filter.
    include(SRC + "history/view/history_view_element.cpp", "history/view/history_view_element.h"),
    (SRC + "history/view/history_view_element.h", "	mutable Flags _flags = Flag(0);\n", "	mutable Flags _flags = Flag(0);\n	mutable uint32 _pingoHidden = 0;\n", 1),
    (SRC + "history/view/history_view_element.cpp", "	return isHiddenByGroup();\n", "	return isHiddenByGroup() || PingoGram::Hides(_data, _pingoHidden);\n", 1),
    (SRC + "history/view/history_view_element.h", "	[[nodiscard]] virtual bool isHidden() const;\n", "	[[nodiscard]] virtual bool isHidden() const;\n	[[nodiscard]] bool pingoFilterChanges() const;\n", 1),
    (SRC + "history/view/history_view_element.cpp", "bool Element::isHidden() const {\n", "bool Element::pingoFilterChanges() const {\n	const auto was = ((_pingoHidden & 1) != 0);\n	return PingoGram::Hides(_data, _pingoHidden) != was;\n}\n\nbool Element::isHidden() const {\n", 1),
    (SRC + "history/view/history_view_element.cpp", "void Element::itemTextUpdated() {\n", "void Element::itemTextUpdated() {\n	_pingoHidden = 0;\n", 1),
    (SRC + "data/data_session.h", "	void requestItemViewRefresh(not_null<const HistoryItem*> item);\n", "	void requestItemViewRefresh(not_null<const HistoryItem*> item);\n	void pingoFilterChanged();\n", 1),
    (SRC + "data/data_session.cpp", "void Session::requestItemViewRefresh(not_null<const HistoryItem*> item) {\n", "void Session::pingoFilterChanged() {\n	auto items = std::vector<FullMsgId>();\n	for (const auto &[item, views] : _views) {\n		if (ranges::any_of(views, &ViewElement::pingoFilterChanges)) {\n			items.push_back(item->fullId());\n		}\n	}\n	for (const auto &id : items) {\n		if (const auto item = message(id)) {\n			requestItemViewRefresh(item);\n		}\n	}\n}\n\nvoid Session::requestItemViewRefresh(not_null<const HistoryItem*> item) {\n", 1),

    # --- Ready answers in the menu of the field.
    include(SRC + "chat_helpers/message_field.cpp", "chat_helpers/message_field.h"),
    (SRC + "chat_helpers/message_field.cpp", "		InitSpellchecker(show, field, args.fieldStyle != nullptr);\n	}\n", "		InitSpellchecker(show, field, args.fieldStyle != nullptr);\n	}\n	field->addContextMenuHook([=](\n			Ui::InputField::ContextMenuRequest request) {\n		PingoGram::AddReplies(request.menu, field);\n	});\n", 1),

    # --- The voice of voice messages. The changed voice comes a little later than the microphone gives it.
    include(SRC + "media/audio/media_audio_capture.cpp", "media/audio/media_audio_capture.h"),
    (SRC + "media/audio/media_audio_capture.cpp", "	base::Timer _timer;\n	QByteArray _captured;\n", "	base::Timer _timer;\n	QByteArray _captured;\n	std::unique_ptr<PingoGram::VoiceChanger> _pingoVoice;\n", 1),
    (SRC + "media/audio/media_audio_capture.cpp", "	_timer.callEach(50);\n	_captured.clear();\n", "	_pingoVoice = _externalProcessing\n		? nullptr\n		: PingoGram::VoiceChanger::Open(kCaptureFrequency);\n	_timer.callEach(50);\n	_captured.clear();\n", 1),
    (SRC + "media/audio/media_audio_capture.cpp", "	if (needResult && !_externalProcessing) {\n", "	const auto pingoVoice = base::take(_pingoVoice);\n	if (needResult && !_externalProcessing) {\n		if (pingoVoice && _error) {\n			_captured.append(pingoVoice->finish());\n		}\n", 1),
    (SRC + "media/audio/media_audio_capture.cpp", """			d->startCorrection,
			samplesFull - samples,
			gsl::make_span(fresh, samples));
""", """			d->startCorrection,
			_pingoVoice ? _pingoVoice->taken() : (samplesFull - samples),
			gsl::make_span(fresh, samples));
		if (_pingoVoice) {
			const auto changed = _pingoVoice->change(
				gsl::make_span(fresh, samples));
			_captured.resize(s);
			_captured.append(changed);
			news = _captured.size();
			samplesFull = d->fullSamples + news / sizeof(short);
		}
""", 1),

    # --- The user's own profile.
    include(SRC + "data/data_user.cpp", "data/data_user.h"),
    (SRC + "data/data_user.cpp", "	return _starsRating;\n", "	if (const auto level = isSelf() ? PingoGram::Level() : 0) {\n		return { .level = level };\n	}\n	return _starsRating;\n", 1),
    (SRC + "data/data_session.cpp", "			| (data.is_verified() ? Flag::Verified : Flag())\n			| (data.is_scam() ? Flag::Scam : Flag())\n			| (data.is_fake() ? Flag::Fake : Flag())\n			| (data.is_bot_inline_geo()", "			| ((data.is_verified()\n				|| (data.is_self()\n					&& PingoGram::On(PingoGram::Switch::Verified)))\n				? Flag::Verified\n				: Flag())\n			| (data.is_scam() ? Flag::Scam : Flag())\n			| (data.is_fake() ? Flag::Fake : Flag())\n			| (data.is_bot_inline_geo()", 1),

    # --- The settings and Pingo above the field.
    (SRC + "ui/menu_icons.style", "menuIconStealth: icon", "menuIconPingo: icon {{ \"menu/pingo\", menuIconColor }};\nmenuIconStealth: icon", 1),
    include(SRC + "settings/sections/settings_main.cpp", "settings/sections/settings_main.h", SHOW),
    (SRC + "settings/sections/settings_main.cpp", "	builder.addSectionButton({\n		.title = tr::lng_settings_section_notify(),\n", "	builder.addButton({\n		.id = u\"main/pingogram\"_q,\n		.title = rpl::single(u\"PingoGram\"_q),\n		.icon = { &st::menuIconPingo },\n		.onClick = [=] { PingoGram::ShowSettings(controller); },\n		.keywords = { u\"pingo\"_q, u\"пинго\"_q, u\"призрак\"_q, u\"голос\"_q },\n	});\n\n	builder.addSectionButton({\n		.title = tr::lng_settings_section_notify(),\n", 1),
    include(SRC + "history/history_widget.cpp", "history/history_widget.h", SHOW),
    (SRC + "history/history_widget.cpp", "	setupSendAsToggle();\n	orderWidgets();\n", "	setupSendAsToggle();\n	PingoGram::AddChatPet(_scroll.data());\n	orderWidgets();\n", 1),
    (SRC + "history/history_widget.cpp", "void HistoryWidget::orderWidgets() {\n", "void HistoryWidget::orderWidgets() {\n	PingoGram::RaiseChatPet(this);\n", 1),
]


# Pictures that the phone has too, and their names here.
ART = HERE.parent / "overlay/files/submodules/TelegramUI/Resources/PingoGram"
PICTURES = {
    "pingo-walk.png": "pingo-walk.png",
    "pingo-ledge@3x.png": "pingo-ledge.png",
    "pingo-snowball@3x.png": "pingo-snowball.png",
    "pingo-snow-dark.png": "pingo-snow.png",
    "pingo-winter-light.jpg": "pingo-winter-light.jpg",
    "pingo-winter-dark.jpg": "pingo-winter-dark.jpg",
    "pingo-nature-1.jpg": "pingo-nature-1.jpg",
    "pingo-nature-2.jpg": "pingo-nature-2.jpg",
    "pingo-nature-3.jpg": "pingo-nature-3.jpg",
    "pingo-nature-4.jpg": "pingo-nature-4.jpg",
}


def pictures(to):
    to = pathlib.Path(to)
    to.mkdir(parents=True, exist_ok=True)
    for name, new in PICTURES.items():
        shutil.copyfile(ART / name, to / new)
    # How the voices sound here: on the phone some of them have a network and sound otherwise.
    for sample in (HERE / "voices").glob("*.mp3"):
        shutil.copyfile(sample, to / sample.name)


def main():
    root = pathlib.Path(sys.argv[1]).resolve()
    texts = {}
    for path, old, new, count in EDITS:
        text = texts.setdefault(path, (root / path).read_text(encoding="utf-8"))
        found = text.count(old)
        if found != count:
            sys.exit(f"{path}: expected {count} of this text, found {found}:\n{old}")
        texts[path] = text.replace(old, new)
    for path, text in texts.items():
        (root / path).write_text(text, encoding="utf-8", newline="\n")
    shutil.copytree(HERE / "files", root, dirs_exist_ok=True)
    pictures(root / "Telegram/Resources/pingo")
    print(f"PingoGram applied: {len(EDITS)} edits in {len(texts)} files")


if __name__ == "__main__":
    main()
