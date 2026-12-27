// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#include "pingo/pingo_unpack.h"

#include <QtCore/QDir>
#include <QtCore/QDirIterator>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>

#include <minizip/unzip.h>

#include <algorithm>
#include <memory>

namespace PingoGram {
namespace {

constexpr auto kPart = 256 * 1024;
constexpr auto kMostFiles = 1000;
constexpr auto kMostBytes = qint64(2) * 1024 * 1024 * 1024;

const auto kOld = QStringLiteral(".pingo-old");

// The library opens files by a name in the language of the system, and folders have names in any. Qt opens them all.
[[nodiscard]] zlib_filefunc_def Files() {
	auto result = zlib_filefunc_def();
	result.zopen_file = [](voidpf, const char *name, int) -> voidpf {
		auto file = std::make_unique<QFile>(QString::fromUtf8(name));
		return file->open(QIODevice::ReadOnly) ? file.release() : nullptr;
	};
	result.zread_file = [](voidpf, voidpf stream, void *to, uLong size) -> uLong {
		const auto read = static_cast<QFile*>(stream)->read(static_cast<char*>(to), qint64(size));
		return (read > 0) ? uLong(read) : 0;
	};
	result.zwrite_file = [](voidpf, voidpf, const void*, uLong) -> uLong {
		return 0;
	};
	result.ztell_file = [](voidpf, voidpf stream) -> long {
		return long(static_cast<QFile*>(stream)->pos());
	};
	result.zseek_file = [](voidpf, voidpf stream, uLong offset, int origin) -> long {
		const auto file = static_cast<QFile*>(stream);
		const auto from = (origin == ZLIB_FILEFUNC_SEEK_CUR)
			? file->pos()
			: (origin == ZLIB_FILEFUNC_SEEK_END)
			? file->size()
			: 0;
		return file->seek(from + qint64(offset)) ? 0 : -1;
	};
	result.zclose_file = [](voidpf, voidpf stream) -> int {
		delete static_cast<QFile*>(stream);
		return 0;
	};
	result.zerror_file = [](voidpf, voidpf stream) -> int {
		return (static_cast<QFile*>(stream)->error() == QFileDevice::NoError) ? 0 : 1;
	};
	return result;
}

[[nodiscard]] bool Safe(const QString &name) {
	if (name.isEmpty()
		|| name.contains(':')
		|| name.contains('\\')
		|| name.contains(QChar(0))
		|| name.startsWith('/')) {
		return false;
	}
	const auto parts = name.split('/');
	return std::none_of(parts.begin(), parts.end(), [](const QString &part) {
		return part.isEmpty() || part == u"." || part == u"..";
	});
}

} // namespace

std::optional<std::vector<QString>> Unpack(
		const QString &archive,
		const QString &folder) {
	auto files = Files();
	const auto zip = unzOpen2(archive.toUtf8().constData(), &files);
	if (!zip) {
		return std::nullopt;
	}
	struct Closer {
		unzFile zip;
		~Closer() {
			unzClose(zip);
		}
	} closer{ zip };

	auto result = std::vector<QString>();
	auto part = QByteArray(kPart, Qt::Uninitialized);
	auto total = qint64();
	auto code = unzGoToFirstFile(zip);
	while (code == UNZ_OK) {
		char raw[512] = { 0 };
		auto info = unz_file_info();
		if (unzGetCurrentFileInfo(zip, &info, raw, sizeof(raw) - 1, nullptr, 0, nullptr, 0) != UNZ_OK
			|| info.size_filename >= sizeof(raw) - 1) {
			return std::nullopt;
		}
		const auto name = QString::fromUtf8(raw);
		if (!name.endsWith('/')) {
			if (!Safe(name) || int(result.size()) == kMostFiles) {
				return std::nullopt;
			}
			const auto path = folder + '/' + name;
			auto file = QFile(path);
			if (!QDir().mkpath(QFileInfo(path).path())
				|| !file.open(QIODevice::WriteOnly)
				|| unzOpenCurrentFile(zip) != UNZ_OK) {
				return std::nullopt;
			}
			while (true) {
				const auto read = unzReadCurrentFile(zip, part.data(), kPart);
				total += read;
				if (read < 0 || total > kMostBytes || file.write(part.constData(), read) != read) {
					unzCloseCurrentFile(zip);
					return std::nullopt;
				} else if (!read) {
					break;
				}
			}
			// This is where the sum of the file is checked.
			if (unzCloseCurrentFile(zip) != UNZ_OK || !file.flush()) {
				return std::nullopt;
			}
			result.push_back(name);
		}
		code = unzGoToNextFile(zip);
	}
	if (code != UNZ_END_OF_LIST_OF_FILE || result.empty()) {
		return std::nullopt;
	}
	return result;
}

bool PutInPlace(
		const std::vector<QString> &names,
		const QString &from,
		const QString &to) {
	struct Done {
		QString path;
		bool hadOld = false;
	};
	auto done = std::vector<Done>();
	const auto back = [&] {
		for (auto i = done.rbegin(); i != done.rend(); ++i) {
			QFile::remove(i->path);
			if (i->hadOld) {
				QFile::rename(i->path + kOld, i->path);
			}
		}
		return false;
	};
	for (const auto &name : names) {
		const auto path = to + '/' + name;
		const auto hadOld = QFile::exists(path);
		if (!QDir().mkpath(QFileInfo(path).path())
			|| (QFile::exists(path + kOld) && !QFile::remove(path + kOld))
			|| (hadOld && !QFile::rename(path, path + kOld))) {
			return back();
		}
		done.push_back({ path, hadOld });
		if (!QFile::rename(from + '/' + name, path)) {
			return back();
		}
	}
	return true;
}

void RemoveOld(const QString &folder) {
	// Only where the program keeps its files, not the whole of a folder the user may have put it in.
	auto places = std::vector<QString>{ folder };
	auto inside = QDirIterator(
		folder + QStringLiteral("/modules"),
		QDir::Dirs | QDir::NoDotAndDotDot,
		QDirIterator::Subdirectories);
	places.push_back(folder + QStringLiteral("/modules"));
	while (inside.hasNext()) {
		places.push_back(inside.next());
	}
	for (const auto &place : places) {
		const auto old = QDir(place).entryInfoList({ '*' + kOld }, QDir::Files);
		for (const auto &file : old) {
			QFile::remove(file.filePath());
		}
	}
}

} // namespace PingoGram
