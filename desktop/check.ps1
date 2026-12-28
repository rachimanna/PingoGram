# Installs PingoGram as a user would, opens it, turns a function on and off with the mouse, and removes it.
param([string]$Setup, [string]$Shots)
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @'
using System;
using System.Runtime.InteropServices;
public struct Rect { public int Left, Top, Right, Bottom; }
public struct Place { public int X, Y; }
public static class Screen1 {
	[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
	[DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr window, out Rect rect);
	[DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr window, ref Place place);
	[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
	[DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr window, int x, int y, int width, int height, bool paint);
	[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
	[DllImport("user32.dll")] public static extern void mouse_event(uint what, uint x, uint y, uint data, UIntPtr more);
}
'@

New-Item -ItemType Directory -Force $Shots | Out-Null
$folder = "$env:APPDATA\PingoGram"
$program = "$folder\PingoGram.exe"
$icon = "$([Environment]::GetFolderPath('Desktop'))\PingoGram.lnk"
$menu = "$([Environment]::GetFolderPath('Programs'))\PingoGram.lnk"

function Shot([string]$name) {
	$area = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
	$picture = [System.Drawing.Bitmap]::new($area.Width, $area.Height)
	$canvas = [System.Drawing.Graphics]::FromImage($picture)
	$canvas.CopyFromScreen($area.Location, [System.Drawing.Point]::Empty, $area.Size)
	$picture.Save("$Shots\$name.png")
	# Also into the log, smaller: there it can be read without downloading anything.
	$small = [System.Drawing.Bitmap]::new($picture, [int]($area.Width * 0.8), [int]($area.Height * 0.8))
	$bytes = [System.IO.MemoryStream]::new()
	$small.Save($bytes, [System.Drawing.Imaging.ImageFormat]::Jpeg)
	Write-Host "::group::Picture $name"
	Write-Host "PICTURE $name $([Convert]::ToBase64String($bytes.ToArray()))"
	Write-Host '::endgroup::'
	$small.Dispose(); $canvas.Dispose(); $picture.Dispose()
}

# Opens the program and waits for its window, which it makes 1000x700 inside.
function Open([string]$data) {
	$process = Start-Process $program -ArgumentList '-workdir', $data -PassThru
	for ($i = 0; $i -lt 60 -and !$process.HasExited -and !$process.MainWindowHandle; ++$i) {
		Start-Sleep 1
		$process.Refresh()
	}
	if ($process.HasExited) { throw "PingoGram closed by itself, code $($process.ExitCode)" }
	if (!$process.MainWindowHandle) { throw 'PingoGram shows no window' }
	# The first window is not always the one that stays, and it still takes its own size for a while.
	$whole = [Rect]::new(); $inside = [Rect]::new()
	for ($i = 0; $i -lt 10; ++$i) {
		Start-Sleep 1
		$process.Refresh()
		if ($process.HasExited) { throw "PingoGram closed by itself, code $($process.ExitCode)" }
		$window = $process.MainWindowHandle
		[void][Screen1]::GetWindowRect($window, [ref]$whole)
		[void][Screen1]::GetClientRect($window, [ref]$inside)
		if ($inside.Right -eq 1000 -and $inside.Bottom -eq 700) { break }
		$moved = [Screen1]::MoveWindow($window, 8, 8,
			1000 + ($whole.Right - $whole.Left) - $inside.Right,
			700 + ($whole.Bottom - $whole.Top) - $inside.Bottom, $true)
		Write-Host "Window $window '$($process.MainWindowTitle)': $($inside.Right)x$($inside.Bottom) inside, moved: $moved"
	}
	if ($inside.Right -ne 1000 -or $inside.Bottom -ne 700) { throw 'The window does not take its size' }
	[void][Screen1]::SetForegroundWindow($process.MainWindowHandle)
	Start-Sleep 5
	return $process
}

function Close($process) {
	$process.Refresh()
	if ($process.HasExited) { throw "PingoGram closed by itself, code $($process.ExitCode)" }
	Stop-Process $process
	$process.WaitForExit()
}

function Click($process, [int]$left, [int]$fromBottom) {
	$inside = [Rect]::new(); $place = [Place]::new()
	[void][Screen1]::GetClientRect($process.MainWindowHandle, [ref]$inside)
	$place.X = $left
	$place.Y = $inside.Bottom - $fromBottom
	[void][Screen1]::ClientToScreen($process.MainWindowHandle, [ref]$place)
	Write-Host "Click at $($place.X), $($place.Y); the window is $($inside.Right)x$($inside.Bottom) inside"
	[void][Screen1]::SetCursorPos($place.X, $place.Y)
	Start-Sleep -Milliseconds 300
	[Screen1]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
	Start-Sleep -Milliseconds 80
	[Screen1]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
	Start-Sleep 2
}

function Kept([string]$data) {
	if (Test-Path "$data\tdata\pingo") { (Get-FileHash "$data\tdata\pingo").Hash } else { 'none' }
}

$run = Start-Process $Setup -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -PassThru -Wait
if ($run.ExitCode) { throw "The installer ended with $($run.ExitCode)" }
foreach ($file in $program, "$folder\pingo_core.dll", $icon, $menu) {
	if (!(Test-Path $file)) { throw "The installer did not put $file" }
}
Write-Host 'Installed, the icon is on the desktop'

$data = "$env:RUNNER_TEMP\pingo"
try {
	$opened = Open $data
	Start-Sleep 5
	Shot 'first-screen'
	Close $opened
	if (!(Select-String -Quiet -Path "$data\log.txt" -Pattern 'Pingo: settings opened')) {
		throw 'The functions of PingoGram were not opened'
	}

	$env:PINGO_TRY_SETTINGS = '1'
	$opened = Open $data
	Shot 'settings'
	$before = Kept $data
	# The switch of the deleted messages.
	Click $opened 378 189
	$off = Kept $data
	Shot 'settings-off'
	Click $opened 378 189
	$on = Kept $data
	Shot 'settings-on'
	Write-Host "Kept before $before, after a click $off, after another $on"
	if ($before -eq $off -or $off -eq $on) { throw 'The switch does not work' }
	Close $opened
	Write-Host 'The switch works'
} finally {
	$env:PINGO_TRY_SETTINGS = $null
	Get-Process PingoGram -ErrorAction SilentlyContinue | Stop-Process
	Get-Content "$data\log.txt" -ErrorAction SilentlyContinue | Select-Object -Last 40
}

Start-Sleep 2
$run = Start-Process "$folder\unins000.exe" -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -PassThru -Wait
Start-Sleep 5
if ((Test-Path $program) -or (Test-Path $icon)) { throw 'It was not removed' }
Write-Host 'Removed'
