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
UPDATE = '#include "pingo/pingo_update.h"\n'
LOCK = '#include "pingo/pingo_lock.h"\n'
KEPT = '#include "pingo/pingo_kept.h"\n'


def include(path, after, ours=INCLUDE):
    return (path, f'#include "{after}"\n', f'#include "{after}"\n{ours}', 1)


EDITS = [
    # --- Our files and the core.
    ("Telegram/CMakeLists.txt", "    tray.cpp\n", "    pingo/pingo.cpp\n    pingo/pingo.h\n    pingo/pingo_card.cpp\n    pingo/pingo_card.h\n    pingo/pingo_kept.cpp\n    pingo/pingo_kept.h\n    pingo/pingo_lock.cpp\n    pingo/pingo_lock.h\n    pingo/pingo_news.cpp\n    pingo/pingo_news.h\n    pingo/pingo_page.cpp\n    pingo/pingo_page.h\n    pingo/pingo_pet.cpp\n    pingo/pingo_pet.h\n    pingo/pingo_show.cpp\n    pingo/pingo_show.h\n    pingo/pingo_skin.cpp\n    pingo/pingo_skin.h\n    pingo/pingo_snow.cpp\n    pingo/pingo_snow.h\n    pingo/pingo_unpack.cpp\n    pingo/pingo_unpack.h\n    pingo/pingo_update.cpp\n    pingo/pingo_update.h\n    pingo/pingo_welcome.cpp\n    pingo/pingo_welcome.h\n    tray.cpp\n", 1),
    ("Telegram/CMakeLists.txt", "    qrc/emoji_1.qrc\n", "    qrc/pingo.qrc\n    qrc/emoji_1.qrc\n", 1),
    ("Telegram/CMakeLists.txt", "target_include_directories(Telegram PRIVATE ${src_loc})\n", """target_include_directories(Telegram PRIVATE ${src_loc} ${PINGO_CORE}/include)
if (WIN32)
    # Qt asks the system for names of servers through the second one.
    target_link_libraries(Telegram PRIVATE ${PINGO_CORE}/pingo_core.dll.lib dnsapi)
    target_link_options(Telegram PRIVATE /DELAYLOAD:pingo_core.dll)
elseif (APPLE)
    # As an option, not as a library: CMake would add the folder of this computer to the paths of the program.
    target_link_options(Telegram PRIVATE ${PINGO_CORE}/libpingo_core.dylib)
    # What nothing calls is left out, as Xcode does for a new program.
    target_link_options(Telegram PRIVATE -Wl,-dead_strip)
    add_custom_command(TARGET Telegram PRE_LINK
        COMMAND mkdir -p $<TARGET_FILE_DIR:Telegram>/../Frameworks
        COMMAND cp ${PINGO_CORE}/libpingo_core.dylib $<TARGET_FILE_DIR:Telegram>/../Frameworks/)
endif()
set(PINGO_BUILD 0 CACHE STRING "Number of this build of PingoGram. Without it the program looks for no updates.")
set_source_files_properties(${src_loc}/pingo/pingo_update.cpp PROPERTIES COMPILE_DEFINITIONS PINGO_BUILD=${PINGO_BUILD})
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

    # --- The Mac: its own name there too, and it starts again by itself, for Telegram's updater is not in it.
    ("Telegram/CMakeLists.txt", '        set(bundle_identifier "com.tdesktop.Telegram")\n    endif()\n    set(bundle_entitlements "Telegram.entitlements")\n    set(output_name "Telegram")\n', '        set(bundle_identifier "io.github.pingogram.desktop")\n    endif()\n    set(bundle_entitlements "Telegram.entitlements")\n    set(output_name "Telegram")\n    if (APPLE)\n        set(output_name "PingoGram")\n    endif()\n', 1),
    ("Telegram/CMakeLists.txt", "        en\n        de\n", "        en\n        ru\n        de\n", 1),
    ("Telegram/Telegram.plist", "Telegram Desktop messaging app", "PingoGram", 1),
    ("Telegram/Telegram.plist", "We need access to your microphone so that you can record voice messages and make calls.", "Микрофон нужен для голосовых сообщений и звонков.", 1),
    ("Telegram/Telegram.plist", "We need access to your camera so that you can record video messages and make video calls.", "Камера нужна для видеосообщений и видеозвонков.", 1),
    ("Telegram/Telegram.plist", "We need access to your location so that you can send your current locations.", "Геопозиция нужна, чтобы отправить её в чат.", 1),
    ("Telegram/Telegram.plist", "We need access to Bluetooth so that you can sign in with a passkey from your phone over a QR code.", "Bluetooth нужен, чтобы войти с ключом доступа на телефоне по QR-коду.", 1),
    (SRC + "platform/mac/global_menu_mac.mm", ': u"Telegram"_q;', ': u"PingoGram"_q;', 1),
    (SRC + "platform/mac/global_menu_mac.mm", 'addMenu(u"Telegram"_q)', 'addMenu(u"PingoGram"_q)', 1),
    (SRC + "platform/mac/global_menu_mac.mm", 'u"About Telegram"_q', 'u"About PingoGram"_q', 1),
    (SRC + "platform/mac/global_menu_mac.mm", 'u"Show Telegram"_q', 'u"Show PingoGram"_q', 1),
    (SRC + "platform/mac/global_menu_mac.mm", "tr::lng_mac_menu_show(tr::now)", 'tr::lng_mac_menu_show(tr::now).replace(u"Telegram"_q, u"PingoGram"_q)', 1),
    (SRC + "platform/mac/launcher_mac.mm", """#ifdef OS_MAC_STORE
	// In AppStore version we don't have Updater.
	// We just relaunch our app.
	if (action == UpdaterLaunch::JustRelaunch) {
""", """	// There is no Updater here. We just relaunch our app.
	if (action == UpdaterLaunch::JustRelaunch) {
		NSArray *again = cRestartingToSettings() ? @[@"-tosettings"] : @[];
""", 1),
    (SRC + "platform/mac/launcher_mac.mm", "dictionaryWithObject:[NSArray array] forKey", "dictionaryWithObject:again forKey", 1),
    (SRC + "platform/mac/launcher_mac.mm", "		return true;\n	}\n#endif // OS_MAC_STORE\n", "		return true;\n	}\n", 1),
    (SRC + "platform/mac/specific_mac.mm", """@"Telegram Desktop can't start from here";""", '@"Перенесите PingoGram в «Программы»";', 1),
    (SRC + "platform/mac/specific_mac.mm", """@"macOS started this copy of Telegram Desktop "
		@"from a read-only temporary location (App Translocation), so it "
		@"can't use its own folder. Please reinstall the app and launch it "
		@"again.";""", """@"Отсюда macOS не даёт программе работать. "
		@"Перетащите PingoGram в папку «Программы» и откройте её там.";""", 1),
    (SRC + "platform/mac/specific_mac.mm", '[alert addButtonWithTitle:@"Quit"]', '[alert addButtonWithTitle:@"Закрыть"]', 1),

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
    (SRC + "history/history_item.cpp", "	unarmMediaDestroy();\n	const auto wasServiceMessage = _isServiceMessage;\n", "	unarmMediaDestroy();\n	if (PingoGram::KeepsOnce(this)) {\n		PingoGram::Keep(this, true);\n		if (const auto selfdestruct = Get<HistoryServiceSelfDestruct>()) {\n			selfdestruct->destructAt = TimeId();\n		}\n		return;\n	}\n	const auto wasServiceMessage = _isServiceMessage;\n", 1),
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
    (SRC + "history/history_widget.cpp", "void HistoryWidget::fieldChanged() {\n", "void HistoryWidget::fieldChanged() {\n\tPingoGram::ChatInputChanged(this);\n", 1),
    include(SRC + "history/view/controls/history_view_compose_controls.cpp", "history/view/controls/history_view_compose_controls.h", SHOW),
    (SRC + "history/view/controls/history_view_compose_controls.cpp", "void ComposeControls::fieldChanged() {\n", "void ComposeControls::fieldChanged() {\n\tPingoGram::ChatInputChanged(_field.get());\n", 1),
    (SRC + "history/history_widget.cpp", "	setupSendAsToggle();\n	orderWidgets();\n", "	setupSendAsToggle();\n	PingoGram::AddChatPet(_scroll.data());\n	orderWidgets();\n", 1),
    (SRC + "history/history_widget.cpp", "void HistoryWidget::orderWidgets() {\n", "void HistoryWidget::orderWidgets() {\n	PingoGram::RaiseChatPet(this);\n", 1),

    # --- What was deleted stays after a restart: the server's own bytes are kept and put back between its messages.
    include(SRC + "history/history.cpp", "history/history.h", KEPT),
    (SRC + "history/history.cpp", "			owner().updateEditedMessage(message);\n		}\n		return result;\n	}\n", "			owner().updateEditedMessage(message);\n		}\n		PingoGram::Seen(result, message);\n		return result;\n	}\n", 1),
    (SRC + "history/history.cpp", "		return makeMessage(id, data, localFlags);\n	});\n", "		return makeMessage(id, data, localFlags);\n	});\n	PingoGram::Seen(result, message);\n", 1),
    (SRC + "history/history.cpp", "	if (slice.isEmpty()) {\n		_loadedAtTop = true;\n", "	if (slice.isEmpty()) {\n		const auto kept = createItems(PingoGram::WithKept(this, slice, true));\n		if (!kept.empty()) {\n			addCreatedOlderSlice(kept);\n		}\n		_loadedAtTop = true;\n", 1),
    (SRC + "history/history.cpp", "	if (const auto added = createItems(slice); !added.empty()) {\n		addCreatedOlderSlice(added);\n", "	const auto added = createItems(PingoGram::WithKept(this, slice, true));\n	if (!added.empty()) {\n		addCreatedOlderSlice(added);\n", 1),
    (SRC + "history/history.cpp", "	if (const auto added = createItems(slice); !added.empty()) {\n		Assert(!isBuildingFrontBlock());\n", "	const auto added = createItems(PingoGram::WithKept(this, slice, false));\n	if (!added.empty()) {\n		Assert(!isBuildingFrontBlock());\n", 1),
    (SRC + "history/history.cpp", "		_loadedAtTop = _loadedAtBottom = markEmpty;\n	} else {\n", "		_loadedAtTop = _loadedAtBottom = markEmpty;\n	} else {\n		PingoGram::ForgetAll(this);\n", 1),
    (SRC + "history/history.cpp", "	Tgw::ClearDatesStorage(this, minDate, maxDate);\n", "	Tgw::ClearDatesStorage(this, minDate, maxDate);\n	PingoGram::ForgetAll(this, minDate, maxDate);\n", 1),
    include(SRC + "data/data_histories.cpp", "pingo/pingo.h", KEPT),
    (SRC + "data/data_histories.cpp", "			if (item->isRegular()) {\n				history->rememberDeletedMessage(itemId.msg);\n", "			if (item->isRegular()) {\n				PingoGram::Forget(item);\n				history->rememberDeletedMessage(itemId.msg);\n", 1),
    include(SRC + "data/data_session.cpp", "pingo/pingo.h", KEPT),
    (SRC + "data/data_session.cpp", "	groups().unregisterMessage(item);\n	removeDependencyMessage(item);\n", "	groups().unregisterMessage(item);\n	PingoGram::Gone(item);\n	removeDependencyMessage(item);\n", 1),
    (SRC + "data/data_session.cpp", "		Reactions::CheckUnknownForUnread(this, data);\n		return;\n	}\n	if (existing->isLocalUpdateMedia()", "		Reactions::CheckUnknownForUnread(this, data);\n		return;\n	} else if (PingoGram::IsKept(existing)) {\n		return;\n	}\n	PingoGram::Seen(existing, data);\n	if (existing->isLocalUpdateMedia()", 1),
    (SRC + "data/data_session.cpp", "				&& updateExistingMessage(data)) {\n", "				&& updateExistingMessage(data)) {\n				if (const auto sent = this->message(\n						peerFromMTP(data.vpeer_id()),\n						data.vid().v)) {\n					PingoGram::Seen(sent, message);\n				}\n", 1),
    include(SRC + "history/history_item.cpp", "pingo/pingo.h", KEPT),
    (SRC + "history/history_item.cpp", "	if (item->out() || item->hasUnreadMediaFlag()) {\n		return false;\n", "	if (item->out()\n		|| item->hasUnreadMediaFlag()\n		|| PingoGram::IsKept(item)) {\n		return false;\n", 1),
    (SRC + "history/history_item.cpp", "					.ttlSeconds = media.vttl_seconds().value_or_empty(),\n					.spoiler = (media.is_spoiler()\n", "					.ttlSeconds = PingoGram::IsKept(item)\n						? 0\n						: media.vttl_seconds().value_or_empty(),\n					.spoiler = (media.is_spoiler()\n", 1),
    (SRC + "history/history_item.cpp", "				.ttlSeconds = media.vttl_seconds().value_or_empty(),\n				.videoCover", "				.ttlSeconds = PingoGram::IsKept(item)\n					? 0\n					: media.vttl_seconds().value_or_empty(),\n				.videoCover", 1),
    (SRC + "storage/storage_account.cpp", "	auto names = collectGoodNames();\n	_draftsMap.clear();\n", "	auto names = collectGoodNames();\n	ScheduleRemoveFolder(_basePath + u\"pingo\"_q);\n	_draftsMap.clear();\n", 1),

    # --- Snow behind the messages, in topics as well, and Pingo there too.
    (SRC + "history/history_widget.cpp", "	auto p = QPainter(this);\n	const auto clip = e->rect();\n	if (_list) {\n		const auto restrictionHidden", "	auto p = QPainter(this);\n	const auto clip = e->rect();\n	PingoGram::PaintChatSnow(p, this, clip);\n	if (_list) {\n		const auto restrictionHidden", 1),
    include(SRC + "history/view/history_view_chat_section.cpp", "history/view/history_view_chat_section.h", SHOW),
    (SRC + "history/view/history_view_chat_section.cpp", "	_scroll->show();\n	_scroll->setOverscrollBg(", "	_scroll->show();\n	PingoGram::AddChatPet(_scroll.get());\n	_scroll->setOverscrollBg(", 1),
    (SRC + "history/view/history_view_chat_section.cpp", "void ChatWidget::orderWidgets() {\n", "void ChatWidget::orderWidgets() {\n	PingoGram::RaiseChatPet(this);\n", 1),
    (SRC + "history/view/history_view_chat_section.cpp", "	SectionWidget::PaintBackground(controller(), _theme.get(), this, bg);\n\n	const auto bar", "	SectionWidget::PaintBackground(controller(), _theme.get(), this, bg);\n	{\n		auto p = QPainter(this);\n		PingoGram::PaintChatSnow(p, this, bg);\n	}\n\n	const auto bar", 1),

    # --- Major, Hold and PingoGram in place of the check beside the user's own name.
    include(SRC + "ui/unread_badge.cpp", "ui/unread_badge.h"),
    (SRC + "ui/unread_badge.cpp", "	const auto nameWidth = descriptor.nameWidth;\n	descriptor.verified->paint(\n", "	const auto nameWidth = descriptor.nameWidth;\n	const auto seal = PingoGram::SealOf(descriptor.peer);\n	if (seal && descriptor.premiumFg) {\n		PingoGram::PaintSeal(p, *seal, style::rtlrect(\n			rectForName.x() + std::min(nameWidth, rectForName.width() - iconw),\n			rectForName.y(),\n			iconw,\n			descriptor.verified->height(),\n			descriptor.outerWidth), (*descriptor.premiumFg)->c);\n		return iconw;\n	}\n	descriptor.verified->paint(\n", 1),
    include(SRC + "info/profile/info_profile_badge.cpp", "info/profile/info_profile_badge.h"),
    (SRC + "info/profile/info_profile_badge.h", "		EmojiStatusId emojiStatusId;\n\n", "		EmojiStatusId emojiStatusId;\n		int pingoSeal = -1; // A mark of PingoGram in place of the check.\n\n", 1),
    (SRC + "info/profile/info_profile_badge.cpp", "			if (icon) {\n				auto p = QPainter(check);\n", "			if (_content.pingoSeal >= 0) {\n				auto p = QPainter(check);\n				PingoGram::PaintSeal(\n					p,\n					PingoGram::Seal(_content.pingoSeal),\n					check->rect(),\n					(_overrideSt ? *_overrideSt : style).premiumFg->c);\n			} else if (icon) {\n				auto p = QPainter(check);\n", 1),
    (SRC + "info/profile/info_profile_badge.cpp", "	return BadgeValue(peer) | rpl::map([=](BadgeType badge) {\n		if (badge != BadgeType::Verified) {\n			badge = BadgeType::None;\n		}\n		return Badge::Content{ badge };\n", "	return rpl::combine(\n		BadgeValue(peer),\n		rpl::single(rpl::empty) | rpl::then(PingoGram::Changes())\n	) | rpl::map([=](BadgeType badge, rpl::empty_value) {\n		if (badge != BadgeType::Verified) {\n			badge = BadgeType::None;\n		}\n		const auto seal = PingoGram::SealOf(peer);\n		return Badge::Content{\n			.badge = badge,\n			.pingoSeal = (seal && badge == BadgeType::Verified)\n				? int(*seal)\n				: -1,\n		};\n", 1),
    include(SRC + "info/profile/info_profile_actions.cpp", "info/profile/info_profile_actions.h", INCLUDE + SHOW),
    (SRC + "info/profile/info_profile_actions.cpp", "		_blocks.add(makePersonalChannel(user));\n		_blocks.addSeparator();\n", "		_blocks.add(PingoGram::MakeAccountCard(_blocks.layout(), user));\n		_blocks.addSeparator();\n		_blocks.add(makePersonalChannel(user));\n		_blocks.addSeparator();\n", 1),
    (SRC + "info/profile/info_profile_actions.cpp", "		_blocks.add(makeAddAsContact(user));\n		addBotVerify();\n", "		_blocks.add(makeAddAsContact(user));\n		addBotVerify();\n		if (user->isSelf()) {\n			const auto note = [=] {\n				return rpl::single(\n					rpl::empty\n				) | rpl::then(PingoGram::Changes()) | rpl::map([=] {\n					return PingoGram::SealNote(user);\n				});\n			};\n			_blocks.addNote({\n				.text = note() | rpl::map([](const QString &text) {\n					return TextWithEntities{ text };\n				}),\n				.shown = note() | rpl::map([](const QString &text) {\n					return !text.isEmpty();\n				}) | rpl::distinct_until_changed(),\n			});\n		}\n", 1),

    # --- Chats under a password.
    include(SRC + "mainwidget.cpp", "mainwidget.h", LOCK + UPDATE),
    (SRC + "mainwidget.cpp", "	cSetOtherOnline(0);\n", "	cSetOtherOnline(0);\n	PingoGram::WatchUpdates();\n", 1),
    (SRC + "mainwidget.cpp", "		return;\n	} else if (auto peer = session().data().peerLoaded(peerId)) {\n		if (peer->migrateTo()) {\n			peer = peer->migrateTo();\n			peerId = peer->id;\n", "		return;\n	} else if (peerId && PingoGram::HoldsChat(\n			_controller,\n			peerId,\n			(params.activation == anim::activation::background),\n			crl::guard(this, [=] {\n				_controller->showPeerHistory(peerId, params, showAtMsgId);\n			}))) {\n		return;\n	} else if (auto peer = session().data().peerLoaded(peerId)) {\n		if (peer->migrateTo()) {\n			peer = peer->migrateTo();\n			peerId = peer->id;\n", 1),
    include(SRC + "window/window_session_controller.cpp", "window/window_session_controller.h", LOCK),
    (SRC + "window/window_session_controller.cpp", "	const auto forced = params.forceTopicsList;\n	if (showForumInDifferentWindow(", "	const auto forced = params.forceTopicsList;\n	if (PingoGram::HoldsChat(\n			this,\n			forum->peer()->id,\n			(params.activation == anim::activation::background),\n			crl::guard(this, [=, channel = forum->channel()] {\n				if (const auto now = channel->forum()) {\n					showForum(now, params, showAtMsgId);\n				}\n			}))) {\n		return;\n	} else if (showForumInDifferentWindow(", 1),
    (SRC + "window/window_session_controller.cpp", "		const SectionShow &params) {\n	return showRepliesForMessage(\n		topic->history(),\n		topic->rootId(),\n", "		const SectionShow &params) {\n	const auto controller = parentController();\n	const auto history = topic->history();\n	const auto rootId = topic->rootId();\n	if (PingoGram::HoldsChat(\n			controller,\n			history->peer->id,\n			(params.activation == anim::activation::background),\n			crl::guard(controller, [=] {\n				controller->showRepliesForMessage(\n					history,\n					rootId,\n					itemId,\n					params);\n			}))) {\n		return;\n	}\n	return showRepliesForMessage(\n		topic->history(),\n		topic->rootId(),\n", 1),
    include(SRC + "window/window_chat_preview.cpp", "window/window_chat_preview.h", LOCK),
    (SRC + "window/window_chat_preview.cpp", "	return channel && channel->isCommunity();\n", "	return (channel && channel->isCommunity())\n		|| (peer && PingoGram::IsUnderPassword(peer->id));\n", 1),
    include(SRC + "window/window_peer_menu.cpp", "window/window_peer_menu.h", INCLUDE + LOCK),
    (SRC + "window/window_peer_menu.cpp", "	addToggleTopicClosed();\n	addToggleFolder();\n	if (const auto user = _peer->asUser()) {\n", "	addToggleTopicClosed();\n	addToggleFolder();\n	if (PingoGram::On(PingoGram::Switch::Lock)\n		&& history\n		&& !_peer->isSelf()) {\n		const auto controller = _controller;\n		const auto peer = _peer;\n		_addAction(\n			(PingoGram::IsUnderPassword(peer->id)\n				? u\"Убрать пароль\"_q\n				: u\"Закрыть паролем\"_q),\n			[=] { PingoGram::ToggleLock(controller, peer); },\n			&st::menuIconLock);\n	}\n	if (const auto user = _peer->asUser()) {\n", 1),
    include(SRC + "window/notifications_manager.cpp", "window/notifications_manager.h", LOCK),
    (SRC + "window/notifications_manager.cpp", "	result.hideMessageText = hideEverything\n", "	result.hideMessageText = hideEverything\n		|| (peer && PingoGram::IsUnderPassword(peer->id))\n", 1),
    include(SRC + "dialogs/ui/dialogs_message_view.cpp", "dialogs/ui/dialogs_message_view.h", LOCK),
    (SRC + "dialogs/ui/dialogs_message_view.cpp", "	auto preview = item->toPreview(options);\n	_leftIcon", "	auto preview = item->toPreview(options);\n	if (PingoGram::IsUnderPassword(item->history()->peer->id)) {\n		preview = { .text = { u\"Закрыт паролем\"_q } };\n	}\n	_leftIcon", 1),

    # --- The first screen and signing in: our photos, and a card for whatever Telegram asks.
    (SRC + "intro/intro_step.h", "	[[nodiscard]] virtual bool hasBack() const;\n", "	[[nodiscard]] virtual bool hasBack() const;\n	[[nodiscard]] virtual bool pingoNamed() const {\n		return false;\n	}\n", 1),
    (SRC + "intro/intro_step.cpp", "		_slideAnimation->setOverflowHidden(false);\n", "		// Not over the photos beside the card.\n		_slideAnimation->setOverflowHidden(true);\n", 1),
    (SRC + "intro/intro_start.h", "	void setInnerFocus() override;\n\nprivate:\n	rpl::event_stream<> _nextButtonFocusRequests;\n", """	void setInnerFocus() override;
	bool pingoNamed() const override {
		return true;
	}

protected:
	void resizeEvent(QResizeEvent *e) override;

private:
	void start(const QString &languageId);

	const object_ptr<Ui::RoundButton> _english;
	rpl::event_stream<> _nextButtonFocusRequests;
""", 1),
    (SRC + "intro/intro_start.cpp", '#include "lang/lang_keys.h"\n', '#include "lang/lang_cloud_manager.h"\n#include "lang/lang_instance.h"\n#include "lang/lang_keys.h"\n', 1),
    (SRC + "intro/intro_start.cpp", '#include "main/main_app_config.h"\n', '#include "main/main_app_config.h"\n#include "ui/widgets/buttons.h"\n#include "styles/style_intro.h"\n', 1),
    (SRC + "intro/intro_start.cpp", """: Step(parent, account, data, true) {
	setMouseTracking(true);
	setTitleText(rpl::single(u"Telegram Desktop"_q));
	setDescriptionText(tr::lng_intro_about());
	show();
}

void StartWidget::submit() {
	account().destroyStaleAuthorizationKeys();
""", """: Step(parent, account, data)
, _english(
	this,
	rpl::single(u"Continue in English"_q),
	st::introNextButton) {
	setMouseTracking(true);
	_english->setBrushOverride(QColor(6, 14, 28, 150));
	_english->setTextFgOverride(QColor(255, 255, 255));
	_english->setClickedCallback([=] { start(u"en"_q); });
	show();
}

void StartWidget::resizeEvent(QResizeEvent *e) {
	Step::resizeEvent(e);
	_english->moveToLeft(
		contentLeft(),
		contentTop()
			+ st::introNextTop
			+ st::introNextButton.height
			+ st::introSettingsSkip);
}

void StartWidget::submit() {
	start(u"ru"_q);
}

void StartWidget::start(const QString &languageId) {
	if (Lang::LanguageIdOrDefault(Lang::Id()) != languageId) {
		Lang::CurrentCloudManager().switchToLanguage(languageId);
	}
	account().destroyStaleAuthorizationKeys();
""", 1),
    (SRC + "intro/intro_start.cpp", "	return tr::lng_start_msgs();\n", "	return rpl::single(u\"Продолжить на русском\"_q);\n", 1),
    include(SRC + "intro/intro_widget.cpp", "mainwindow.h", INCLUDE + SHOW),
    include(SRC + "intro/intro_widget.h", "ui/rp_widget.h", '#include "pingo/pingo_welcome.h"\n'),
    (SRC + "intro/intro_widget.h", "	const not_null<Main::Account*> _account;\n	std::optional<MTP::Sender> _api;\n", "	const not_null<Main::Account*> _account;\n	const not_null<PingoGram::Welcome*> _pingoWelcome;\n	std::optional<MTP::Sender> _api;\n", 1),
    (SRC + "intro/intro_widget.cpp", ": RpWidget(parent)\n, _account(account)\n", ": RpWidget(parent)\n, _account(account)\n, _pingoWelcome(PingoGram::MakeWelcome(this, controller))\n", 1),
    (SRC + "intro/intro_widget.cpp", "	getStep()->finishInit();\n", """	getStep()->finishInit();

	const auto named = getStep()->pingoNamed();
	_pingoWelcome->setNamed(named, (_stepHistory.size() > 1) || !isHidden());
	_next->entity()->setBrushOverride(named
		? std::make_optional(QBrush(Qt::white))
		: std::nullopt);
	_next->entity()->setTextFgOverride(named
		? std::make_optional(QColor(0x0b, 0x14, 0x20))
		: std::nullopt);
""", 1),
    (SRC + "intro/intro_widget.cpp", "!_resetAccount && !_terms && _nextShown,", "!_resetAccount && !_terms && _nextShown && !getStep()->pingoNamed(),", 3),
    (SRC + "intro/intro_widget.cpp", "	auto hasCover = getStep()->hasCover();\n", "	auto hasCover = getStep()->pingoNamed();\n", 1),
    (SRC + "intro/intro_widget.cpp", "	auto stepHasCover = getStep()->hasCover();\n", "	auto stepHasCover = getStep()->pingoNamed();\n	if (_changeLanguage) {\n		_changeLanguage->toggle(\n			!_resetAccount && !_terms && _nextShown && !stepHasCover,\n			anim::type::normal);\n	}\n", 1),
    (SRC + "intro/intro_widget.cpp", "		const auto stepHasCover = getStep()->hasCover();\n", "		const auto stepHasCover = getStep()->pingoNamed();\n", 1),
    (SRC + "intro/intro_widget.cpp", "	p.fillRect(e->rect(), st::windowBg);\n", "", 1),
    # It covers everything, so it steps aside for the change between accounts.
    (SRC + "intro/intro_widget.cpp", "void Widget::hideControls() {\n	getStep()->hide();\n", "void Widget::hideControls() {\n	getStep()->hide();\n	_pingoWelcome->hide();\n", 1),
    (SRC + "intro/intro_widget.cpp", "void Widget::showControls() {\n	getStep()->show();\n", "void Widget::showControls() {\n	_pingoWelcome->show();\n	getStep()->show();\n", 1),
    (SRC + "intro/intro_widget.cpp", "		step->setGeometry(rect());\n	}\n", "		step->setGeometry(rect());\n	}\n	_pingoWelcome->setGeometry(rect());\n", 1),
    (SRC + "intro/intro_widget.cpp", "	const auto controlsTop = anim::interpolate(\n		_controlsTopFrom,\n		getStep()->hasCover() ? st::introCoverHeight : 0,\n		shown);\n	_settings->moveToRight(skip, controlsTop + skip);\n", """	const auto contentTop = getStep()->contentTop();
	_pingoWelcome->setPlaces(
		contentTop,
		QRect(
			(width() - st::introNextButton.width) / 2,
			contentTop + st::introNextTop,
			st::introNextButton.width,
			st::introNextButton.height));
	const auto card = _pingoWelcome->card();
	const auto cardRight = width() - card.x() - card.width();
	const auto cardBelow = height() - card.y() - card.height();
	const auto controlsTop = card.y();
	_settings->moveToRight(cardRight + skip, controlsTop + skip);
""", 1),
    (SRC + "intro/intro_widget.cpp", "			skip + _settings->width() + skip,\n", "			cardRight + skip + _settings->width() + skip,\n", 2),
    (SRC + "intro/intro_widget.cpp", "	_back->moveToLeft(0, controlsTop);\n", "	_back->moveToLeft(card.x(), controlsTop);\n", 1),
    (SRC + "intro/intro_widget.cpp", "			height() - st::introResetBottom - _resetAccount->height());\n", "			height() - cardBelow - st::introResetBottom - _resetAccount->height());\n", 1),
    (SRC + "intro/intro_widget.cpp", "			height() - st::introTermsBottom - _terms->height());\n", "			height() - cardBelow - st::introTermsBottom - _terms->height());\n", 1),

    # --- Our name where the program names itself, and shortcuts of its own beside those of the official one.
    (SRC + "window/window_main_menu.cpp", '		u"Telegram Desktop"_q,\n		u"https://desktop.telegram.org"_q));\n', '		u"PingoGram"_q,\n		u"https://pingogram.github.io"_q));\n', 1),
    (SRC + "window/notifications_manager_default.cpp", 'TextWithEntities{ u"Telegram Desktop"_q }', 'TextWithEntities{ u"PingoGram"_q }', 1),
    (SRC + "platform/win/windows_app_user_model_id.cpp", 'u"Telegram Desktop/Telegram.lnk"_q', 'u"PingoGram.lnk"_q', 1),
    (SRC + "platform/win/windows_app_user_model_id.cpp", 'u"Telegram Win (Unofficial)/Telegram.lnk"_q', 'u"PingoGram/PingoGram.lnk"_q', 1),
    (SRC + "platform/win/windows_app_user_model_id.cpp", 'u"Telegram.lnk"_q', 'u"PingoGram.lnk"_q', 2),
    include(SRC + "boxes/about_box.cpp", "boxes/about_box.h", '#include "pingo/pingo_update.h"\n'),
    (SRC + "boxes/about_box.cpp", '	box->setTitle(u"Telegram Desktop"_q);\n', '	box->setTitle(u"PingoGram"_q);\n', 1),
    (SRC + "boxes/about_box.cpp", """	return tr::lng_about_text1(
		lt_api_link,
		tr::lng_about_text1_api(tr::url(u"https://core.telegram.org/api"_q)),
		tr::marked);
""", """	return rpl::single(TextWithEntities{ u"Сборка %1. Сделан на основе Telegram Desktop."_q.arg(
		PingoGram::Build()) });
""", 1),
    (SRC + "window/main_window.cpp", 'user.isEmpty() ? u"Telegram"_q : user;', 'user.isEmpty() ? u"PingoGram"_q : user;', 1),
    (SRC + "window/window_saved_windows.cpp", '(user.isEmpty() ? u"Telegram"_q : user)', '(user.isEmpty() ? u"PingoGram"_q : user)', 1),
    (SRC + "window/window_restore_shell.cpp", 'value.isEmpty()) ? u"Telegram"_q : value', 'value.isEmpty()) ? u"PingoGram"_q : value', 1),
    (SRC + "core/crash_report_window.cpp", 'title.isEmpty() ? u"Telegram"_q : title', 'title.isEmpty() ? u"PingoGram"_q : title', 1),
    (SRC + "settings/sections/settings_notifications.cpp", 'elided(u"Telegram Desktop"_q, ', 'elided(u"PingoGram"_q, ', 1),
    # These words come from Telegram's servers in the language of the user.
    (SRC + "tray.cpp", ": tr::lng_open_from_tray(tr::now);\n", ': tr::lng_open_from_tray(tr::now).replace(u"Telegram"_q, u"PingoGram"_q);\n', 1),
    (SRC + "tray.cpp", "	_tray.addAction(tr::lng_quit_from_tray(), [] { Core::Quit(); });\n", """	_tray.addAction(
		tr::lng_quit_from_tray() | rpl::map([](QString text) {
			return text.replace(u"Telegram"_q, u"PingoGram"_q);
		}),
		[] { Core::Quit(); });
""", 1),
    (SRC + "platform/win/integration_win.cpp", "tr::lng_quit_from_tray(tr::now).toStdWString()", 'tr::lng_quit_from_tray(tr::now).replace(u"Telegram"_q, u"PingoGram"_q).toStdWString()', 1),
    # The core is opened at once, so the user learns at once if it is not there.
    include(SRC + "core/application.cpp", "core/application.h"),
    (SRC + "core/application.cpp", "	startShortcuts();\n	emojiImages().start(\n", "	startShortcuts();\n	PingoGram::Start();\n	emojiImages().start(\n", 1),
]


# Pictures that the phone has too, and their names here.
ART = HERE.parent / "overlay/files/submodules/TelegramUI/Resources/PingoGram"
PICTURES = {
    "pingo-walk.png": "pingo-walk.png",
    "pingo-ledge@3x.png": "pingo-ledge.png",
    "pingo-snowball@3x.png": "pingo-snowball.png",
    "pingo-snow-dark.png": "pingo-snow.png",
    "pingo-seal-crown@3x.png": "pingo-seal-crown.png",
    "pingo-seal-hold@3x.png": "pingo-seal-hold.png",
    "pingo-seal-pingo@3x.png": "pingo-seal-pingo.png",
    "pingo-winter-light.jpg": "pingo-winter-light.jpg",
    "pingo-winter-dark.jpg": "pingo-winter-dark.jpg",
    "pingo-nature-1.jpg": "pingo-nature-1.jpg",
    "pingo-nature-2.jpg": "pingo-nature-2.jpg",
    "pingo-nature-3.jpg": "pingo-nature-3.jpg",
    "pingo-nature-4.jpg": "pingo-nature-4.jpg",
    "pingo-logo.png": "pingo-logo.png",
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
