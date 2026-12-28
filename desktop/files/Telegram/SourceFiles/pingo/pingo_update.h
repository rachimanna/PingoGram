// PingoGram. GPL-3.0-or-later, as Telegram Desktop.
#pragma once

namespace PingoGram {

// The number of this build.
[[nodiscard]] int Build();

// Asks the site for a newer PingoGram soon after the start and then every two hours, shows what is new and puts it in
// place of this one. Sends nothing about the user. Further calls do nothing.
void WatchUpdates();

} // namespace PingoGram
