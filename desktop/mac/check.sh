#!/bin/bash
# Installs PingoGram as a user would, opens it, turns a function on and off with the mouse, and starts it again by itself.
#   check.sh <PingoGram.dmg> <folder for the pictures>
set -euo pipefail
dmg=$1; shots=$2
app=/Applications/PingoGram.app
data=$RUNNER_TEMP/pingo
mkdir -p "$shots"

shot() {
	screencapture -x "$shots/$1.png"
	# Also into the log, smaller: there it can be read without downloading anything.
	sips -s format jpeg -s formatOptions 60 --resampleWidth 1200 "$shots/$1.png" --out "$RUNNER_TEMP/small.jpg" >/dev/null
	echo "::group::Picture $1"
	echo "PICTURE $1 $(base64 -i "$RUNNER_TEMP/small.jpg" | tr -d '\n')"
	echo "::endgroup::"
}

ask() { osascript -e "tell application \"System Events\" to tell process \"PingoGram\" to $1"; }

# Opens the program and gives its window a size of 1000x728, with the title.
start() {
	"$app/Contents/MacOS/PingoGram" -workdir "$data" >"$RUNNER_TEMP/said.txt" 2>&1 &
	pid=$!
	for _ in $(seq 60); do
		sleep 1
		if ! kill -0 $pid 2>/dev/null; then cat "$RUNNER_TEMP/said.txt"; echo "::error::PingoGram closed by itself"; exit 1; fi
		if [ "$(ask 'count windows' 2>/dev/null || echo 0)" != 0 ]; then break; fi
	done
	ask 'set frontmost to true'
	for _ in $(seq 10); do
		sleep 1
		ask 'set position of window 1 to {20, 40}' || true
		ask 'set size of window 1 to {1000, 728}' || true
		size=$(ask 'get size of window 1' || true)
		if [ "$size" = '1000, 728' ]; then break; fi
	done
	echo "The window: $size, at $(ask 'get position of window 1')"
	sleep 5
}

stop() {
	if ! kill -0 $pid 2>/dev/null; then echo "::error::PingoGram closed by itself"; exit 1; fi
	kill $pid; wait $pid 2>/dev/null || true
}

finish() {
	pkill -x PingoGram 2>/dev/null || true
	tail -n 40 "$data/log.txt" 2>/dev/null || true
	ls -t ~/Library/Logs/DiagnosticReports/PingoGram* 2>/dev/null | head -1 | while read -r fall; do head -c 6000 "$fall"; done || true
}
trap finish EXIT

sw_vers; uname -m
hdiutil attach "$dmg" -noautoopen -mountpoint /Volumes/PingoGram >/dev/null
open /Volumes/PingoGram; sleep 6
shot dmg
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true' || true
sleep 3; shot dmg-dark
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to false' || true
ditto /Volumes/PingoGram/PingoGram.app "$app"
osascript -e 'tell application "Finder" to close every window' || true
hdiutil detach /Volumes/PingoGram >/dev/null || true
codesign --verify --deep --strict --verbose=2 "$app"
lipo -archs "$app/Contents/MacOS/PingoGram"
otool -L "$app/Contents/MacOS/PingoGram" | grep -v "/System/Library\|/usr/lib" || true
echo "Installed"

start
shot first-screen
stop
grep -q 'Pingo: settings opened' "$data/log.txt" || { echo "::error::The functions of PingoGram were not opened"; exit 1; }

kept() { if [ -f "$data/tdata/pingo" ]; then shasum -a 256 <"$data/tdata/pingo"; else echo none; fi; }
export PINGO_TRY_SETTINGS=1
start
shot settings
before=$(kept)
# The switch of the deleted messages.
click() { cliclick "c:$1,$2"; sleep 2; }
read -r x y < <(ask 'get position of window 1' | tr -d ,)
read -r width height < <(ask 'get size of window 1' | tr -d ,)
click $((x + 378)) $((y + height - 189)); off=$(kept); shot settings-off
click $((x + 378)) $((y + height - 189)); on=$(kept); shot settings-on
echo "Kept before $before, after a click $off, after another $on"
if [ "$before" = "$off" ] || [ "$off" = "$on" ]; then echo "::error::The switch does not work"; exit 1; fi
stop
echo "The switch works"

# After some settings the program closes and opens again. This time it takes the folder of its own.
unset PINGO_TRY_SETTINGS
# The new program gets all the variables of the old one, and would close and open again without end. So this library,
# loaded into both, takes the variable away from every program but the first.
cat >"$RUNNER_TEMP/once.c" <<'END'
#include <fcntl.h>
#include <stdlib.h>
__attribute__((constructor)) static void once(void) {
	const char *mark = getenv("PINGO_ONCE");
	if (mark && open(mark, O_CREAT | O_EXCL | O_WRONLY, 0600) < 0) {
		unsetenv("PINGO_TRY_RESTART");
	}
}
END
clang -dynamiclib -o "$RUNNER_TEMP/once.dylib" "$RUNNER_TEMP/once.c"
PINGO_ONCE="$RUNNER_TEMP/once" DYLD_INSERT_LIBRARIES="$RUNNER_TEMP/once.dylib" PINGO_TRY_RESTART=1 \
	"$app/Contents/MacOS/PingoGram" -workdir "$data" >/dev/null 2>&1 &
pid=$!
for _ in $(seq 30); do sleep 1; kill -0 $pid 2>/dev/null || break; done
if kill -0 $pid 2>/dev/null; then echo "::error::PingoGram does not close to start again"; exit 1; fi
for _ in $(seq 20); do sleep 1; pgrep -x PingoGram >/dev/null && break; done
pgrep -x PingoGram || { echo "::error::PingoGram closed and did not open again"; exit 1; }
# The program has a window before anyone sees it, so this asks what is really on the screen.
seen() {
	osascript -l JavaScript -e 'ObjC.import("CoreGraphics"); ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, 0))).filter(w => w.kCGWindowOwnerName === "PingoGram" && w.kCGWindowLayer === 0 && w.kCGWindowBounds.Width > 300).length' || echo 0
}
from=$SECONDS; windows=0
for i in $(seq 60); do
	windows=$(seen)
	echo "After $((SECONDS - from)) seconds: on the screen $windows, in all $(ask 'count windows' 2>&1 || true), programs $(pgrep -x PingoGram | tr '\n' ' ')"
	if [ "$windows" != 0 ]; then break; fi
	if [ $((i % 20)) = 0 ]; then shot "waiting-$i"; fi
	sleep 1
done
first=$(pgrep -x PingoGram | tr '\n' ' ')
sleep 12; shot restarted
last=$(pgrep -x PingoGram | tr '\n' ' ')
echo "Programs: $first, and 12 seconds later: $last"
if [ "$first" != "$last" ]; then echo "::error::PingoGram does not stay open"; exit 1; fi
echo "What it wrote:"; cat "$HOME/Library/Application Support/PingoGram/log.txt" || true
if [ "$windows" = 0 ]; then echo "::error::PingoGram opened again without a window"; exit 1; fi
ls "$HOME/Library/Application Support/PingoGram"
echo "It starts again by itself"
