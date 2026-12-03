; Wandering Duo Windows Installer (Inno Setup 7)

#define MyAppName "Wandering Duo"
#define MyAppVersion "1.0.0"
#define MyAppPublisher "Wandering Duo Studio"
#define MyAppURL "https://github.com/wandering-duo-studio"
#define MyAppExeName "WanderingDuo.exe"
#define MyEacExeName "start_protected_game.exe"
#define MyAppUserModelId "WanderingDuoStudio.WanderingDuo"
#define MyUninstallRegKey "Software\Microsoft\Windows\CurrentVersion\Uninstall\{{8F4C2A1E-9B7D-46E3-A2C8-5D1F47E9B206}_is1"

[Setup]
AppId={{8F4C2A1E-9B7D-46E3-A2C8-5D1F47E9B206}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
AppComments=Neon Co-op Precision Platformer with EOS SDK v1.20 & Easy Anti-Cheat
AppContact={#MyAppPublisher}
DefaultDirName={autopf}\Wandering Duo
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
DisableWelcomePage=no
DisableDirPage=no
DisableProgramGroupPage=no
DisableReadyPage=no
AlwaysShowComponentsList=yes
ShowComponentSizes=yes
AlwaysShowDirOnReadyPage=yes
AlwaysShowGroupOnReadyPage=yes
CreateUninstallRegKey=yes
Uninstallable=yes
UninstallDisplayIcon={app}\app_icon.ico
UninstallDisplayName={#MyAppName}
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=..\build
OutputBaseFilename=WanderingDuo_Setup_x64
SetupIconFile=..\assets\sprites\app_icon.ico
ExtraDiskSpaceRequired=125829120
CloseApplications=yes
RestartApplications=no
Compression=lzma2/ultra64
SolidCompression=yes
LZMADictionarySize=131072
LZMANumFastBytes=273
LZMAUseSeparateProcess=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
VersionInfoVersion=1.0.0.0
VersionInfoCompany={#MyAppPublisher}
VersionInfoProductName={#MyAppName}
VersionInfoProductVersion=1.0.0.0
VersionInfoDescription=Wandering Duo Setup

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "japanese"; MessagesFile: "compiler:Languages\Japanese.isl"
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"
Name: "french"; MessagesFile: "compiler:Languages\French.isl"

[Types]
Name: "full"; Description: "Full installation (Core Game + EOS & EAC + Bonus Levels + Extra Assets)"
Name: "minimal"; Description: "Core installation only (Core Game + EOS SDK v1.20 & Easy Anti-Cheat)"
Name: "custom"; Description: "Custom installation (Choose optional bonus levels & extra assets)"; Flags: iscustom

[Components]
Name: "core"; Description: "Wandering Duo Core Game, EOS SDK v1.20 & Easy Anti-Cheat (Required)"; Types: full minimal custom; Flags: fixed
Name: "bonus_levels"; Description: "Bonus Sample Levels Pack (3 Custom Workshop Challenges)"; Types: full
Name: "extra_assets"; Description: "Extra Cosmetic Assets Pack (Alt Plasma Ship/UFO Skins & Themed UI Decor)"; Types: full

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "startmenuicon"; Description: "Create &Start Menu shortcuts (Wandering Duo logo + Uninstall)"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\build\staging_thin\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: core
Source: "..\assets\sprites\app_icon.ico"; DestDir: "{app}"; Flags: ignoreversion; Components: core
Source: "..\build\staging_packs\bonus_levels\*.gdx.json"; DestDir: "{app}\packs\bonus_levels"; Flags: ignoreversion; Components: bonus_levels
Source: "..\build\staging_packs\extra_assets\extra_assets.vpak"; DestDir: "{app}\packs"; Flags: ignoreversion; Components: extra_assets
Source: "..\build\runtime_trailer.bin"; Flags: dontcopy

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyEacExeName}"; WorkingDir: "{app}"; IconFilename: "{app}\app_icon.ico"; Comment: "Launch Wandering Duo (EOS + Easy Anti-Cheat)"; AppUserModelID: "{#MyAppUserModelId}"; Tasks: startmenuicon
Name: "{group}\Uninstall {#MyAppName}"; Filename: "{uninstallexe}"; IconFilename: "{app}\app_icon.ico"; Comment: "Uninstall Wandering Duo"; Tasks: startmenuicon
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyEacExeName}"; WorkingDir: "{app}"; IconFilename: "{app}\app_icon.ico"; Comment: "Launch Wandering Duo (EOS + Easy Anti-Cheat)"; AppUserModelID: "{#MyAppUserModelId}"; Tasks: desktopicon

[Registry]
Root: HKA; Subkey: "Software\Microsoft\Windows\CurrentVersion\App Paths\{#MyAppExeName}"; ValueType: string; ValueName: ""; ValueData: "{app}\{#MyEacExeName}"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Microsoft\Windows\CurrentVersion\App Paths\{#MyAppExeName}"; ValueType: string; ValueName: "Path"; ValueData: "{app}"
Root: HKA; Subkey: "{#MyUninstallRegKey}"; ValueType: dword; ValueName: "NoModify"; ValueData: 1
Root: HKA; Subkey: "{#MyUninstallRegKey}"; ValueType: dword; ValueName: "NoRepair"; ValueData: 1

[UninstallDelete]
Type: files; Name: "{app}\WanderingDuo.exe"
Type: files; Name: "{app}\start_protected_game.exe"
Type: files; Name: "{app}\EOSSDK-Win64-Shipping.dll"
Type: files; Name: "{app}\libeosg.windows.template_release.x86_64.dll"
Type: files; Name: "{app}\xaudio2_9redist.dll"
Type: files; Name: "{app}\integrity.sig"
Type: filesandordirs; Name: "{app}\EasyAntiCheat"
Type: filesandordirs; Name: "{app}\packs"
Type: dirifempty; Name: "{app}"

[Run]
Filename: "{app}\EasyAntiCheat\EasyAntiCheat_EOS_Setup.exe"; Parameters: "install fa9ef3b2340e411cb99136cb2bb586a4"; Flags: runhidden waituntilterminated; Check: FileExists(ExpandConstant('{app}\EasyAntiCheat\EasyAntiCheat_EOS_Setup.exe'))
Filename: "{app}\{#MyEacExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent; Check: FileExists(ExpandConstant('{app}\{#MyEacExeName}'))

[UninstallRun]
Filename: "{app}\EasyAntiCheat\EasyAntiCheat_EOS_Setup.exe"; Parameters: "uninstall fa9ef3b2340e411cb99136cb2bb586a4"; Flags: runhidden waituntilterminated; RunOnceId: "UninstallEAC"; Check: FileExists(ExpandConstant('{app}\EasyAntiCheat\EasyAntiCheat_EOS_Setup.exe'))

[Code]
const
  GODOT_TPZ_URL = 'https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz';
  GODOT_RANGE = '1243455716-1281346115';
  GODOT_EXE_SHA256 = 'd34d36f3be1a6c49c56525ae86469b92e4f417ddf0b43cf00dd80c385c4b0562';

  EOSG_ZIP_URL = 'https://github.com/3ddelano/epic-online-services-godot/releases/download/2.3.1/epic-online-services-godot-windows-56238973e2cd7ac9ac99ca14f88934465f0a8997.zip';
  EOSG_ZIP_SHA256 = '929d1fcb24c9f10834408f5c9fb80d76a6c942b2deadff553ff3f0ff57a30ee1';

  UNINSTALL_REG_SUBKEY = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{8F4C2A1E-9B7D-46E3-A2C8-5D1F47E9B206}_is1';

var
  DetectedOsSummary: String;
  IsArm64Host: Boolean;

function InitializeSetup(): Boolean;
var
  Ver: TWindowsVersion;
  OsLabel, ArchLabel: String;
begin
  Result := True;
  if not IsWin64 then
  begin
    if not WizardSilent then
      MsgBox('Wandering Duo requires a 64-bit version of Windows 10 (1803+) or Windows 11.', mbCriticalError, MB_OK);
    Result := False;
    Exit;
  end;

  GetWindowsVersionEx(Ver);
  if (Ver.Major < 10) or ((Ver.Major = 10) and (Ver.Build < 17063)) then
  begin
    if not WizardSilent then
      MsgBox('Wandering Duo requires Windows 10 build 17063 (version 1803) or newer.', mbCriticalError, MB_OK);
    Result := False;
    Exit;
  end;

  if Ver.Build >= 22000 then
    OsLabel := 'Windows 11'
  else
    OsLabel := 'Windows 10';

  IsArm64Host := (ProcessorArchitecture = paARM64);
  if IsArm64Host then
    ArchLabel := 'ARM64 (x64 emulation)'
  else
    ArchLabel := 'x64';

  DetectedOsSummary := OsLabel + ' ' + ArchLabel + ' (Build ' + IntToStr(Ver.Build) + ')';
end;

procedure InitializeWizard();
begin
  WizardForm.WelcomeLabel2.Caption :=
    WizardForm.WelcomeLabel2.Caption + #13#10#13#10 +
    'Detected OS: ' + DetectedOsSummary + #13#10 +
    'EOS SDK v1.20 & Easy Anti-Cheat are always installed by default.' + #13#10 +
    'Use Custom setup to choose optional Bonus Levels and Extra Cosmetic Assets.';
end;

function AppendBinaryFile(const TargetFile, SuffixFile: String): Boolean;
var
  Data: AnsiString;
begin
  Result := False;
  if LoadStringFromFile(SuffixFile, Data) then
    Result := SaveStringToFile(TargetFile, Data, True);
end;

function GetDirSizeKB(const DirPath: String): Cardinal;
var
  FindRec: TFindRec;
  SubKB: Cardinal;
begin
  Result := 0;
  if FindFirst(AddBackslash(DirPath) + '*', FindRec) then
  begin
    try
      repeat
        if (FindRec.Name <> '.') and (FindRec.Name <> '..') then
        begin
          if (FindRec.Attributes and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
          begin
            SubKB := GetDirSizeKB(AddBackslash(DirPath) + FindRec.Name);
            Result := Result + SubKB;
          end
          else
          begin
            Result := Result + Cardinal((FindRec.SizeLow + 1023) div 1024) + (FindRec.SizeHigh * 4194304);
          end;
        end;
      until not FindNext(FindRec);
    finally
      FindClose(FindRec);
    end;
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  SysDir, TmpDir, AppDir: String;
  RtZip, TrailerBin, RtOutDir, RtExe, EosZip, EosOutDir, EosBinDir: String;
  ResultCode: Integer;
  TotalKB: Cardinal;
begin
  if CurStep <> ssPostInstall then
    Exit;

  SysDir := ExpandConstant('{sys}');
  TmpDir := ExpandConstant('{tmp}');
  AppDir := ExpandConstant('{app}');

  // 1. Download & SHA-256 verify Godot 4.7.2 Windows x64 runtime
  WizardForm.StatusLabel.Caption := 'Downloading Godot 4.7.2 runtime (36 MB)...';
  RtZip := TmpDir + '\godot_rt.zip';
  TrailerBin := TmpDir + '\runtime_trailer.bin';
  RtOutDir := TmpDir + '\rt_out';
  ExtractTemporaryFile('runtime_trailer.bin');
  ForceDirectories(RtOutDir);

  if not Exec(SysDir + '\curl.exe', '-sSL --fail --retry 3 -r ' + GODOT_RANGE + ' -o "' + RtZip + '" "' + GODOT_TPZ_URL + '"', TmpDir, SW_HIDE, ewWaitUntilTerminated, ResultCode) or (ResultCode <> 0) then
    RaiseException('Failed to download Godot 4.7.2 runtime (exit code ' + IntToStr(ResultCode) + ').');

  if not AppendBinaryFile(RtZip, TrailerBin) then
    RaiseException('Failed to assemble runtime archive.');

  if not Exec(SysDir + '\tar.exe', '-xf "' + RtZip + '" -C "' + RtOutDir + '"', TmpDir, SW_HIDE, ewWaitUntilTerminated, ResultCode) or (ResultCode <> 0) then
    RaiseException('Failed to extract Godot 4.7.2 runtime (exit code ' + IntToStr(ResultCode) + ').');

  RtExe := RtOutDir + '\templates\windows_release_x86_64.exe';
  if (not FileExists(RtExe)) or (CompareText(GetSHA256OfFile(RtExe), GODOT_EXE_SHA256) <> 0) then
    RaiseException('SHA-256 verification failed for Godot 4.7.2 runtime.');

  if not FileCopy(RtExe, AppDir + '\WanderingDuo.exe', False) then
    RaiseException('Failed to copy WanderingDuo.exe to installation directory.');

  // 2. Download & SHA-256 verify EOSG GDExtension bridge DLL (keep bundled EOS SDK v1.20.1.2 DLL!)
  WizardForm.StatusLabel.Caption := 'Downloading EOSG bridge libraries...';
  EosZip := TmpDir + '\eosg_win.zip';
  EosOutDir := TmpDir + '\eos_out';
  ForceDirectories(EosOutDir);

  if not Exec(SysDir + '\curl.exe', '-sSL --fail --retry 3 -o "' + EosZip + '" "' + EOSG_ZIP_URL + '"', TmpDir, SW_HIDE, ewWaitUntilTerminated, ResultCode) or (ResultCode <> 0) then
    RaiseException('Failed to download EOSG bridge (exit code ' + IntToStr(ResultCode) + ').');

  if CompareText(GetSHA256OfFile(EosZip), EOSG_ZIP_SHA256) <> 0 then
    RaiseException('SHA-256 verification failed for EOSG bridge archive.');

  if not Exec(SysDir + '\tar.exe', '-xf "' + EosZip + '" -C "' + EosOutDir + '"', TmpDir, SW_HIDE, ewWaitUntilTerminated, ResultCode) or (ResultCode <> 0) then
    RaiseException('Failed to extract EOSG bridge (exit code ' + IntToStr(ResultCode) + ').');

  EosBinDir := EosOutDir + '\epic-online-services-godot\addons\epic-online-services-godot\bin\windows';
  // Only copy fallback EOSSDK DLL if v1.20.1.2 wasn't already bundled
  if not FileExists(AppDir + '\EOSSDK-Win64-Shipping.dll') then
    FileCopy(EosBinDir + '\EOSSDK-Win64-Shipping.dll', AppDir + '\EOSSDK-Win64-Shipping.dll', False);
  FileCopy(EosBinDir + '\libeosg.windows.template_release.x86_64.dll', AppDir + '\libeosg.windows.template_release.x86_64.dll', False);
  FileCopy(EosBinDir + '\x64\xaudio2_9redist.dll', AppDir + '\xaudio2_9redist.dll', False);

  // 3. Update accurate EstimatedSize (KB) in Windows Settings -> Apps uninstall entry
  TotalKB := GetDirSizeKB(AppDir);
  if TotalKB > 0 then
    RegWriteDWordValue(HKA, UNINSTALL_REG_SUBKEY, 'EstimatedSize', TotalKB);
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  SaveDir, LegacyDir: String;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    SaveDir := ExpandConstant('{userappdata}\Godot\app_userdata\Wandering Duo');
    LegacyDir := ExpandConstant('{userappdata}\Godot\app_userdata\gdxv2');
    if (DirExists(SaveDir) or DirExists(LegacyDir)) and (not UninstallSilent) then
    begin
      if MsgBox('Remove saved progress, settings, and cache from:' + #13#10 + SaveDir + '?', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
      begin
        if DirExists(SaveDir) then
          DelTree(SaveDir, True, True, True);
        if DirExists(LegacyDir) then
          DelTree(LegacyDir, True, True, True);
      end;
    end;
  end;
end;
