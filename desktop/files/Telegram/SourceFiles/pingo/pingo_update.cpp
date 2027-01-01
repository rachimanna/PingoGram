// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_update.h"

#include "core/application.h"
#include "pingo/pingo_news.h"
#include "pingo/pingo_unpack.h"
#include "settings.h"
#include "ui/layers/layer_widget.h"
#include "ui/style/style_core_scale.h"
#include "window/themes/window_theme.h"
#include "window/window_controller.h"
#include "styles/style_basic.h"

#include <QtCore/QCryptographicHash>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QProcess>
#include <QtCore/QSaveFile>
#include <QtNetwork/QNetworkAccessManager>
#include <QtNetwork/QNetworkReply>
#include <QtWidgets/QApplication>

#ifndef PINGO_BUILD
#define PINGO_BUILD 0
#endif // PINGO_BUILD

namespace PingoGram {
namespace {

constexpr auto kFirst = crl::time(5 * 1000);
constexpr auto kEach = crl::time(2 * 60 * 60 * 1000);
constexpr auto kBusy = crl::time(20 * 1000); // The user is in some window of Telegram: come later.
constexpr auto kRemind = qint64(24 * 60 * 60);
constexpr auto kSilence = 30 * 1000;
constexpr auto kMostBytes = qint64(1024) * 1024 * 1024;
constexpr auto kMegabyte = 1024 * 1024;

#ifdef Q_OS_MAC
const auto kList = u"https://github.com/pingogram/pingogram.github.io/releases/download/mac-feed/mac.json"_q;
#else // Q_OS_MAC
const auto kList = u"https://github.com/pingogram/pingogram.github.io/releases/download/windows-feed/windows.json"_q;
#endif // Q_OS_MAC
const auto kFiles = u"https://github.com/pingogram/pingogram.github.io/releases/download/"_q;

struct Version {
	int build = 0;
	QUrl file;
	QByteArray sum;
	NewsText news;
};

[[nodiscard]] std::optional<Version> Parse(const QByteArray &data) {
	const auto list = QJsonDocument::fromJson(data).object();
	auto result = Version{
		.build = list[u"build"].toInt(),
		.file = QUrl(list[u"file"].toString()),
		.sum = QByteArray::fromHex(list[u"sha256"].toString().toLatin1()),
	};
	if (result.build <= 0
		|| !result.file.toString().startsWith(kFiles)
		|| result.sum.size() != 32) {
		return std::nullopt;
	}
	const auto news = list[u"news"].toObject();
	for (const auto &value : news[u"added"].toArray()) {
		const auto added = value.toObject();
		result.news.added.push_back({
			added[u"title"].toString(),
			added[u"text"].toString(),
		});
	}
	for (const auto &value : news[u"fixed"].toArray()) {
		const auto fixed = value.toObject();
		auto part = NewsText::Fixed{ fixed[u"about"].toString() };
		for (const auto &what : fixed[u"what"].toArray()) {
			part.what.push_back(what.toString());
		}
		result.news.fixed.push_back(std::move(part));
	}
	return result;
}

#ifdef Q_OS_MAC

// The whole PingoGram.app changes its place with the new one. The old one stays in the folder until the next start:
// the program that runs still reads from it.
[[nodiscard]] bool Install(const QString &archive, const QString &unpacked) {
	const auto run = [](const QString &program, const QStringList &arguments) {
		return QProcess::execute(program, arguments) == 0;
	};
	const auto now = cExeDir() + cExeName();
	const auto fresh = unpacked + u"/PingoGram.app"_q;
	const auto old = unpacked + u"/old"_q;
	if (!QDir().mkpath(unpacked)
		|| !run(u"/usr/bin/ditto"_q, { u"-x"_q, u"-k"_q, archive, unpacked })
		|| !QFile::exists(fresh + u"/Contents/MacOS/PingoGram"_q)) {
		return false;
	}
	// The system marks whatever a program downloads, and would ask again whether to open it.
	run(u"/usr/bin/xattr"_q, { u"-dr"_q, u"com.apple.quarantine"_q, fresh });
	if (!QFile::rename(now, old)) {
		return false;
	} else if (!QFile::rename(fresh, now)) {
		QFile::rename(old, now);
		return false;
	}
	return true;
}

void Clean(const QString &unpacked) {
	QDir(unpacked).removeRecursively();
}

const auto kWhereTo = u"Не получилось заменить программу. Перенесите PingoGram в «Программы» и попробуйте ещё раз."_q;

#else // Q_OS_MAC

[[nodiscard]] bool Install(const QString &archive, const QString &unpacked) {
	const auto name = cExeName();
	auto names = Unpack(archive, unpacked);
	if (!names) {
		return false;
	}
	// The user may call the program otherwise. It comes last: with it the update is there.
	const auto own = u"PingoGram.exe"_q;
	const auto i = std::find(names->begin(), names->end(), own);
	if (i == names->end()) {
		return false;
	}
	names->erase(i);
	if (name != own
		&& !QFile::rename(unpacked + '/' + own, unpacked + '/' + name)) {
		return false;
	}
	names->push_back(name);
	return PutInPlace(*names, unpacked, cExeDir());
}

void Clean(const QString &unpacked) {
	RemoveOld(cExeDir());
	QDir(unpacked).removeRecursively();
}

const auto kWhereTo = u"Не получилось заменить файлы. Переместите папку PingoGram, например, в «Документы» и попробуйте ещё раз."_q;

#endif // Q_OS_MAC

class Updater final : public QObject {
public:
	Updater();

	struct State {
		News::Stage stage = News::Stage::Offered;
		double done = 0.;
		QString words;
	};
	[[nodiscard]] const State &state() const {
		return _state;
	}
	[[nodiscard]] rpl::producer<> changes() const {
		return _changes.events();
	}
	[[nodiscard]] const NewsText &news() const {
		return _version.news;
	}
	void agree();
	void hide(); // The window is closed without an answer.

private:
	void ask();
	void offer();
	void load();
	void place();
	void failed(const QString &words);
	void set(State state);
	[[nodiscard]] QString remembered() const;
	[[nodiscard]] QString archive() const;
	[[nodiscard]] QString unpacked() const;

	QNetworkAccessManager _network;
	QTimer _asking;
	QTimer _offering;
	Version _version;
	State _state;
	bool _shown = false;
	rpl::event_stream<> _changes;

};

[[nodiscard]] Updater *&Instance() {
	static auto result = (Updater*)nullptr;
	return result;
}

class NewsLayer final : public Ui::LayerWidget {
public:
	NewsLayer(QWidget *parent, not_null<Updater*> updater);

	void parentResized() override;

protected:
	void closeHook() override;
	void doSetInnerFocus() override {
		_news->setFocus();
	}
	void resizeEvent(QResizeEvent *e) override {
		_news->setGeometry(rect());
	}

private:
	void create();

	const base::weak_qptr<Updater> _updater;
	std::unique_ptr<News> _news;

};

NewsLayer::NewsLayer(QWidget *parent, not_null<Updater*> updater)
: LayerWidget(parent)
, _updater(updater.get()) {
	create();
	updater->changes() | rpl::on_next([=] {
		const auto &state = updater->state();
		_news->setStage(state.stage, state.done, state.words);
	}, lifetime());
	style::PaletteChanged() | rpl::on_next([=] {
		create();
	}, lifetime());
}

void NewsLayer::create() {
	const auto focused = _news && _news->isAncestorOf(
		QApplication::focusWidget());
	_news = std::make_unique<News>(this, PageLook{
		.regular = static_cast<const QFont&>(st::normalFont),
		.semibold = static_cast<const QFont&>(st::semiboldFont),
		.scale = style::Scale() / 100.,
		.dark = Window::Theme::IsNightMode(),
		.calm = anim::Disabled(),
	}, _updater->news());
	_news->agreed = crl::guard(this, [=] {
		if (const auto updater = _updater.get()) {
			updater->agree();
		}
	});
	_news->closed = crl::guard(this, [=] {
		InvokeQueued(this, [=] { closeLayer(); });
	});
	const auto &state = _updater->state();
	_news->setStage(state.stage, state.done, state.words);
	_news->setGeometry(rect());
	_news->show();
	if (focused) {
		_news->setFocus();
	}
}

void NewsLayer::parentResized() {
	const auto window = parentWidget()->size();
	const auto size = _news->wanted(window);
	setGeometry(QRect(
		QPoint(
			(window.width() - size.width()) / 2,
			(window.height() - size.height()) / 2),
		size));
}

void NewsLayer::closeHook() {
	if (const auto updater = _updater.get()) {
		updater->hide();
	}
}

Updater::Updater() {
	crl::async([archive = archive(), unpacked = unpacked()] {
		QFile::remove(archive);
		Clean(unpacked);
	});
	_offering.setSingleShot(true);
	connect(&_asking, &QTimer::timeout, this, [=] { ask(); });
	connect(&_offering, &QTimer::timeout, this, [=] { offer(); });
	_asking.start(kFirst);
}

QString Updater::remembered() const {
	return cWorkingDir() + u"tdata/pingo-later.json"_q;
}

QString Updater::archive() const {
	return cWorkingDir() + u"tdata/pingo-update.zip"_q;
}

// On the same disk as the program, so its files only change their places.
QString Updater::unpacked() const {
#ifdef Q_OS_MAC
	return cExeDir() + u".pingo-new"_q;
#else // Q_OS_MAC
	return cExeDir() + u"pingo-new"_q;
#endif // Q_OS_MAC
}

void Updater::set(State state) {
	_state = std::move(state);
	_changes.fire({});
}

void Updater::ask() {
	_asking.start(kEach);
	if (_shown || _state.stage != News::Stage::Offered) {
		return;
	}
	auto request = QNetworkRequest(QUrl(kList));
	request.setTransferTimeout(kSilence);
	request.setAttribute(
		QNetworkRequest::CacheLoadControlAttribute,
		QNetworkRequest::AlwaysNetwork);
	const auto reply = _network.get(request);
	connect(reply, &QNetworkReply::finished, this, [=] {
		reply->deleteLater();
		if (reply->error() != QNetworkReply::NoError) {
			return;
		}
		auto version = Parse(reply->read(kMegabyte));
		if (!version
			|| version->build <= PINGO_BUILD
			|| _shown
			|| _state.stage != News::Stage::Offered) {
			return;
		}
		auto file = QFile(remembered());
		if (file.open(QIODevice::ReadOnly)) {
			const auto later = QJsonDocument::fromJson(file.readAll()).object();
			const auto passed = QDateTime::currentSecsSinceEpoch()
				- later[u"when"].toInteger();
			if (later[u"build"].toInt() == version->build
				&& passed >= 0
				&& passed < kRemind) {
				return;
			}
		}
		_version = std::move(*version);
		offer();
	});
}

void Updater::offer() {
	if (_shown) {
		return;
	}
	const auto window = Core::App().activeWindow();
	if (!window
		|| window->locked()
		|| !window->sessionController()
		|| window->isLayerShown()
		|| !window->widget()->isActiveWindow()) {
		_offering.start(kBusy);
		return;
	}
	_shown = true;
	window->showLayer(
		std::make_unique<NewsLayer>(nullptr, this),
		Ui::LayerOption::CloseOther,
		anim::type::normal);
}

void Updater::hide() {
	_shown = false;
	const auto stage = _state.stage;
	if (stage != News::Stage::Offered && stage != News::Stage::Failed) {
		// It goes on without the window, or is in place already.
		return;
	}
	auto file = QSaveFile(remembered());
	if (file.open(QIODevice::WriteOnly)) {
		file.write(QJsonDocument(QJsonObject{
			{ u"build"_q, _version.build },
			{ u"when"_q, QDateTime::currentSecsSinceEpoch() },
		}).toJson(QJsonDocument::Compact));
		file.commit();
	}
	_state = {};
}

void Updater::agree() {
	if (_state.stage == News::Stage::Ready) {
		cSetRestarting(true);
		Core::Quit();
	} else if (_state.stage == News::Stage::Offered
		|| _state.stage == News::Stage::Failed) {
		load();
	}
}

void Updater::failed(const QString &words) {
	set({ News::Stage::Failed, 0., words });
	offer();
}

void Updater::load() {
	const auto file = std::make_shared<QFile>(archive());
	if (!file->open(QIODevice::WriteOnly)) {
		failed(u"Не получилось сохранить файл. Проверьте, есть ли место на диске."_q);
		return;
	}
	set({ News::Stage::Loading, 0., u"Скачиваю"_q });
	auto request = QNetworkRequest(_version.file);
	request.setTransferTimeout(kSilence);
	const auto reply = _network.get(request);
	const auto sum = std::make_shared<QCryptographicHash>(
		QCryptographicHash::Sha256);
	const auto full = std::make_shared<bool>(false);
	const auto take = [=] {
		const auto data = reply->readAll();
		sum->addData(data);
		if (file->write(data) != data.size() || file->size() > kMostBytes) {
			*full = true;
			reply->abort();
		}
	};
	connect(reply, &QNetworkReply::readyRead, this, take);
	const auto shown = std::make_shared<qint64>(-1);
	connect(reply, &QNetworkReply::downloadProgress, this, [=](
			qint64 now,
			qint64 all) {
		const auto step = now / (kMegabyte / 4);
		if (all <= 0 || reply->isFinished() || std::exchange(*shown, step) == step) {
			return;
		}
		set({
			News::Stage::Loading,
			now / double(all),
			u"Скачиваю: %1 из %2 МБ"_q.arg(now / kMegabyte).arg(
				(all + kMegabyte - 1) / kMegabyte),
		});
	});
	connect(reply, &QNetworkReply::finished, this, [=] {
		reply->deleteLater();
		if (!*full && reply->error() == QNetworkReply::NoError) {
			take();
		}
		const auto saved = !*full && file->flush();
		file->close();
		if (*full || (!saved && reply->error() == QNetworkReply::NoError)) {
			failed(u"На диске не хватило места. Освободите его и попробуйте ещё раз."_q);
		} else if (reply->error() != QNetworkReply::NoError) {
			failed(u"Не скачалось. Проверьте интернет и попробуйте ещё раз."_q);
		} else if (sum->result() != _version.sum) {
			failed(u"Файл скачался с ошибкой. Попробуйте ещё раз."_q);
		} else {
			place();
		}
	});
}

void Updater::place() {
	set({ News::Stage::Placing, 1., u"Ставлю"_q });
	crl::async([archive = archive(), unpacked = unpacked()] {
		QDir(unpacked).removeRecursively();
		const auto done = Install(archive, unpacked);
		QFile::remove(archive);
#ifdef Q_OS_MAC
		const auto keep = done;
#else // Q_OS_MAC
		const auto keep = false;
#endif // Q_OS_MAC
		if (!keep) {
			QDir(unpacked).removeRecursively();
		}
		crl::on_main([=] {
			const auto updater = Instance();
			if (!updater) {
				return;
			} else if (!done) {
				updater->failed(kWhereTo);
				return;
			}
			updater->set({
				News::Stage::Ready,
				1.,
				u"Новая версия на месте. Осталось перезапустить PingoGram."_q,
			});
			updater->offer();
		});
	});
}

} // namespace

int Build() {
	return PINGO_BUILD;
}

void WatchUpdates() {
	if (PINGO_BUILD > 0 && !Instance()) {
		Instance() = new Updater();
		QObject::connect(
			QCoreApplication::instance(),
			&QCoreApplication::aboutToQuit,
			[] { delete base::take(Instance()); });
	}
}

} // namespace PingoGram
