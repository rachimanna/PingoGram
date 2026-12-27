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


def include(path, after):
    return (path, f'#include "{after}"\n', f'#include "{after}"\n{INCLUDE}', 1)


EDITS = [
    # --- Our files and the core.
    ("Telegram/CMakeLists.txt", "    tray.cpp\n", "    pingo/pingo.cpp\n    pingo/pingo.h\n    tray.cpp\n", 1),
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
