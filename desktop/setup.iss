; PingoGram for Windows as one file: opens, asks nothing but "install", puts the program on the desktop.
; ISCC.exe /DBuild=12 /DFrom=<folder of the program> /DArt=<folder of the pictures and the icon> /O<where to> setup.iss
#ifndef Build
  #define Build "0"
#endif

[Setup]
; The same as in core/version.h.
AppId={{6E1B0C5A-7D0B-4C43-9B0E-2F5C2D6B7A11}
AppName=PingoGram
AppVersion={#Build}
AppVerName=PingoGram {#Build}
AppPublisher=PingoGram
AppPublisherURL=https://pingogram.github.io
VersionInfoVersion={#Build}.0.0.0
OutputBaseFilename=PingoGram-Setup
; Beside its data, for this user only: Windows does not ask for the administrator, and updates can replace the files.
PrivilegesRequired=lowest
DefaultDirName={userappdata}\PingoGram
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
DisableWelcomePage=no
ShowLanguageDialog=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
CloseApplications=force
RestartApplications=no
Compression=lzma2/max
SolidCompression=yes
SetupIconFile={#Art}\icon.ico
UninstallDisplayName=PingoGram
UninstallDisplayIcon={app}\PingoGram.exe
WizardStyle=modern
WizardImageFile={#Art}\side.bmp
WizardSmallImageFile={#Art}\small.bmp

[Languages]
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[Messages]
ru.WelcomeLabel1=Установка PingoGram
ru.WelcomeLabel2=Программа появится на рабочем столе и в меню «Пуск». Если PingoGram открыт, он закроется.%n%nЕсли PingoGram уже стоит, обновятся только его файлы: вход и настройки останутся.
ru.ClickNext=
ru.ButtonNext=Установить
ru.FinishedHeadingLabel=PingoGram установлен
ru.FinishedLabel=Значок уже на рабочем столе.
ru.FinishedLabelNoIcons=Программа уже на компьютере.
ru.ClickFinish=
en.WelcomeLabel1=Install PingoGram
en.WelcomeLabel2=The app will appear on the desktop and in the Start menu. If PingoGram is open, it will close.%n%nIf you already have PingoGram, only its files are updated: you stay signed in and keep your settings.
en.ClickNext=
en.ButtonNext=Install
en.FinishedHeadingLabel=PingoGram is installed
en.FinishedLabel=Its icon is on the desktop.
en.FinishedLabelNoIcons=The app is on your computer.
en.ClickFinish=

[CustomMessages]
ru.Open=Открыть PingoGram
en.Open=Open PingoGram

[Files]
Source: "{#From}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{userdesktop}\PingoGram"; Filename: "{app}\PingoGram.exe"
Name: "{userprograms}\PingoGram"; Filename: "{app}\PingoGram.exe"

[Run]
Filename: "{app}\PingoGram.exe"; Description: "{cm:Open}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{app}\PingoGram.exe"; Parameters: "-cleanup"; Flags: runhidden; RunOnceId: "Cleanup"

[UninstallDelete]
Type: files; Name: "{app}\log*.txt"
Type: filesandordirs; Name: "{app}\DebugLogs"
Type: filesandordirs; Name: "{app}\tdata"
Type: filesandordirs; Name: "{app}\tdumps"
Type: filesandordirs; Name: "{app}\tupdates"
Type: filesandordirs; Name: "{app}\modules"
Type: dirifempty; Name: "{app}"
