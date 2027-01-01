// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

#include <QtCore/QString>

#include <optional>
#include <vector>

namespace PingoGram {

// Takes everything out of the archive into the folder and gives the names of the files, with "/" in them. Nothing if
// the archive is broken or wants to write past the folder.
[[nodiscard]] std::optional<std::vector<QString>> Unpack(
	const QString &archive,
	const QString &folder);

// Puts the files in the place of those of the program. On Windows files that are in use can't be written over, but can
// be renamed, so the old ones get ".pingo-old" to their names. Either all of them change or none.
[[nodiscard]] bool PutInPlace(
	const std::vector<QString> &names,
	const QString &from,
	const QString &to);

// Removes the files that were left by the last call for this folder.
void RemoveOld(const QString &folder);

} // namespace PingoGram
