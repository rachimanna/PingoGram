// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_lock.h"

#include "base/openssl_help.h"
#include "base/random.h"
#include "base/system_unlock.h"
#include "base/timer.h"
#include "core/application.h"
#include "data/data_peer.h"
#include "data/data_session.h"
#include "data/data_thread.h"
#include "dialogs/ui/dialogs_message_view.h"
#include "history/history.h"
#include "history/history_item.h"
#include "lang/lang_keys.h"
#include "main/main_account.h"
#include "main/main_domain.h"
#include "main/main_session.h"
#include "mtproto/mtproto_auth_key.h"
#include "pingo/pingo.h"
#include "settings.h"
#include "storage/details/storage_file_utilities.h"
#include "ui/layers/generic_box.h"
#include "ui/widgets/buttons.h"
#include "ui/widgets/fields/password_input.h"
#include "ui/widgets/labels.h"
#include "ui/wrap/slide_wrap.h"
#include "window/window_controller.h"
#include "window/window_session_controller.h"
#include "styles/style_layers.h"
#include "styles/style_widgets.h"

#include <QtCore/QFile>
#include <QtCore/QSaveFile>
#include <QtWidgets/QApplication>

namespace PingoGram {
namespace {

constexpr auto kSalt = 32;
constexpr auto kCloseAfter = 5 * 60 * crl::time(1000);

// What the computer itself has in the place of the password.
[[nodiscard]] QString SystemWords(
		[[maybe_unused]] base::SystemUnlockAvailability status) {
#ifdef Q_OS_MAC
	return status.withBiometrics
		? u"Войти по Touch ID"_q
		: status.withCompanion
		? u"Войти с Apple Watch"_q
		: u"Войти с паролем от Mac"_q;
#else // Q_OS_MAC
	return u"Войти через Windows Hello"_q;
#endif // Q_OS_MAC
}

[[nodiscard]] QString PasswordPath() {
	return cWorkingDir() + u"tdata/pingo-lock"_q;
}

[[nodiscard]] QByteArray Hash(const QString &password, const QByteArray &salt) {
	const auto key = Storage::details::CreateLocalKey(password.toUtf8(), salt);
	auto bytes = QByteArray();
	auto stream = QDataStream(&bytes, QIODevice::WriteOnly);
	key->write(stream);
	const auto hash = openssl::Sha256(bytes::make_span(bytes));
	return QByteArray(reinterpret_cast<const char*>(hash.data()), hash.size());
}

[[nodiscard]] QByteArray ReadPassword() {
	auto file = QFile(PasswordPath());
	return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

[[nodiscard]] bool HasPassword() {
	return ReadPassword().size() > kSalt;
}

[[nodiscard]] bool WritePassword(const QString &password) {
	auto salt = QByteArray(kSalt, Qt::Uninitialized);
	base::RandomFill(salt.data(), salt.size());
	auto file = QSaveFile(PasswordPath());
	return file.open(QIODevice::WriteOnly)
		&& (file.write(salt + Hash(password, salt)) > 0)
		&& file.commit();
}

[[nodiscard]] bool Matches(const QString &password) {
	const auto saved = ReadPassword();
	return (saved.size() > kSalt)
		&& (Hash(password, saved.left(kSalt)) == saved.mid(kSalt));
}

// Closes the chats again when the user has been away for long enough.
class Watch final : public QObject {
public:
	Watch() : _timer([=] { close(); }) {
		connect(
			qApp,
			&QGuiApplication::applicationStateChanged,
			this,
			[=](Qt::ApplicationState state) {
				if (state == Qt::ApplicationActive) {
					_timer.cancel();
				} else if (!_open.empty() && !_timer.isActive()) {
					_timer.callOnce(kCloseAfter);
				}
			});
	}

	void opened(not_null<PeerData*> peer) {
		_open[&peer->session()].emplace(peer);
		if (!_known.contains(&peer->session())) {
			const auto session = &peer->session();
			_known.emplace(session);
			session->lifetime().add([=] {
				_open.remove(session);
				_known.remove(session);
			});
		}
	}

private:
	void close() {
		CloseChats();
		for (const auto &[session, peers] : base::take(_open)) {
			for (const auto &peer : peers) {
				if (IsClosed(peer->id)) {
					Core::App().closeChatFromWindows(peer);
				}
			}
		}
	}

	base::flat_map<
		not_null<Main::Session*>,
		base::flat_set<not_null<PeerData*>>> _open;
	base::flat_set<not_null<Main::Session*>> _known;
	base::Timer _timer;

};

[[nodiscard]] Watch &Watching() {
	static const auto result = new Watch();
	return *result;
}

[[nodiscard]] not_null<Ui::PasswordInput*> AddField(
		not_null<Ui::GenericBox*> box,
		const QString &placeholder) {
	const auto &st = st::defaultInputField;
	const auto row = box->addRow(object_ptr<Ui::RpWidget>(box));
	row->resize(row->width(), st.heightMin);
	const auto field = Ui::CreateChild<Ui::PasswordInput>(
		row,
		st,
		rpl::single(placeholder));
	row->sizeValue() | rpl::on_next([=](QSize size) {
		field->resize(size.width(), field->height());
	}, row->lifetime());
	return field;
}

void FillNewPassword(
		not_null<Ui::GenericBox*> box,
		Fn<void()> done) {
	box->setTitle(rpl::single(u"Пароль для чатов"_q));
	box->addRow(object_ptr<Ui::FlatLabel>(
		box,
		u"Один пароль на все закрытые чаты. Восстановить его нельзя, поэтому запомните или запишите."_q,
		st::boxLabel));
	const auto first = AddField(box, u"Новый пароль"_q);
	const auto second = AddField(box, u"Ещё раз"_q);
	const auto error = box->addRow(
		object_ptr<Ui::SlideWrap<Ui::FlatLabel>>(
			box,
			object_ptr<Ui::FlatLabel>(box, QString(), st::boxLabel)));
	error->entity()->setTextColorOverride(st::attentionButtonFg->c);
	error->hide(anim::type::instant);
	const auto tell = [=](const QString &text) {
		error->entity()->setText(text);
		error->show(anim::type::normal);
	};
	const auto submit = [=] {
		if (first->getLastText().isEmpty()) {
			first->setFocus();
			first->showError();
		} else if (first->getLastText() != second->getLastText()) {
			second->setFocus();
			second->showError();
			tell(u"Пароли не совпадают. Введите второй ещё раз."_q);
		} else if (!WritePassword(first->getLastText())) {
			tell(u"Пароль не сохранился. Проверьте, есть ли место на диске."_q);
		} else {
			const auto now = done;
			box->closeBox();
			now();
		}
	};
	box->setFocusCallback([=] { first->setFocusFast(); });
	QObject::connect(first, &Ui::MaskedInputField::submitted, [=] {
		second->setFocus();
	});
	QObject::connect(second, &Ui::MaskedInputField::submitted, submit);
	box->addButton(rpl::single(u"Сохранить пароль"_q), submit);
	box->addButton(tr::lng_cancel(), [=] { box->closeBox(); });
}

void FillPassword(
		not_null<Ui::GenericBox*> box,
		const QString &title,
		const QString &button,
		Fn<void()> done) {
	box->setTitle(rpl::single(title));
	const auto field = AddField(box, u"Пароль"_q);
	const auto error = box->addRow(
		object_ptr<Ui::SlideWrap<Ui::FlatLabel>>(
			box,
			object_ptr<Ui::FlatLabel>(
				box,
				u"Пароль не подошёл. Проверьте язык и Caps Lock."_q,
				st::boxLabel)));
	error->entity()->setTextColorOverride(st::attentionButtonFg->c);
	error->hide(anim::type::instant);
	const auto finish = [=] {
		const auto now = done;
		box->closeBox();
		now();
	};
	const auto submit = [=] {
		if (Matches(field->getLastText())) {
			finish();
			return;
		}
		field->selectAll();
		field->setFocus();
		field->showError();
		error->show(anim::type::normal);
	};
	box->setFocusCallback([=] { field->setFocusFast(); });
	QObject::connect(field, &Ui::MaskedInputField::submitted, submit);
	box->addButton(rpl::single(button), submit);
	box->addButton(tr::lng_cancel(), [=] { box->closeBox(); });

	const auto hello = box->addRow(
		object_ptr<Ui::SlideWrap<Ui::LinkButton>>(
			box,
			object_ptr<Ui::LinkButton>(box, SystemWords({}))));
	hello->hide(anim::type::instant);
	base::SystemUnlockStatus(
		true
	) | rpl::on_next([=](base::SystemUnlockAvailability status) {
		hello->entity()->setText(SystemWords(status));
		hello->toggle(status.available, anim::type::instant);
	}, hello->lifetime());
	const auto weak = base::make_weak(box);
	hello->entity()->setClickedCallback([=] {
		base::SuggestSystemUnlock(box, title, [=](
				base::SystemUnlockResult result) {
			crl::on_main([=] {
				if (weak && result == base::SystemUnlockResult::Success) {
					finish();
				}
			});
		});
	});
}

// Without a password yet, the user makes one up first.
void Ask(
		not_null<Window::SessionController*> controller,
		const QString &title,
		const QString &button,
		Fn<void()> done) {
	controller->show(HasPassword()
		? Box(FillPassword, title, button, done)
		: Box(FillNewPassword, done));
}

} // namespace

bool HoldsChat(
		not_null<Window::SessionController*> controller,
		PeerId peer,
		bool quiet,
		Fn<void()> then) {
	const auto data = controller->session().data().peerLoaded(peer);
	if (!data || !IsUnderPassword(peer)) {
		return false;
	} else if (!IsClosed(peer)) {
		Watching().opened(data);
		return false;
	} else if (!quiet) {
		controller->window().activate();
		Ask(
			controller,
			u"Чат закрыт"_q,
			u"Открыть чат"_q,
			crl::guard(controller, [=] {
				OpenChats();
				Watching().opened(data);
				then();
			}));
	}
	return true;
}

bool IsClosed(PeerId peer) {
	return ChatClosed(peer);
}

bool IsUnderPassword(PeerId peer) {
	return On(Switch::Lock) && ChatCloses(peer);
}

void ToggleLock(
		not_null<Window::SessionController*> controller,
		not_null<PeerData*> peer) {
	const auto on = !ChatCloses(peer->id);
	const auto change = crl::guard(controller, [=] {
		SetChatCloses(peer->id, on);
		if (const auto history = peer->owner().historyLoaded(peer)) {
			// The list of chats shows the last message, or hides it.
			history->lastItemDialogsView().itemInvalidated(
				history->lastMessage());
			history->updateChatListEntry();
		}
		if (on && IsClosed(peer->id)) {
			Core::App().closeChatFromWindows(peer);
		}
	});
	if (on && HasPassword()) {
		CloseChats();
		change();
		controller->showToast(u"Чат закрыт паролем"_q);
	} else {
		Ask(
			controller,
			u"Убрать пароль с чата"_q,
			u"Убрать пароль"_q,
			change);
	}
}

void SwitchLock(not_null<Window::SessionController*> controller, bool on) {
	if (on || !HasPassword()) {
		Set(Switch::Lock, on);
		return;
	}
	Ask(controller, u"Открыть все чаты"_q, u"Выключить"_q, [] {
		// With the next chat the user makes up a new password.
		QFile::remove(PasswordPath());
		Set(Switch::Lock, false);
	});
}

} // namespace PingoGram
