; ==============================================================================
; AcPlanner Inno Setup Configuration Script
; ==============================================================================
; Istruzioni d'uso:
; 1. Eseguire la build release di Flutter da terminale nella root del progetto:
;    flutter build windows --release
; 2. Aprire questo file (installer/acplanner.iss) con Inno Setup Compiler.
; 3. Avviare la build dell'installer premendo "Build" (o Ctrl+F9).
; ==============================================================================

; DEBUG NOTICE:
; Il backend (ac_backend.exe) è già embedded negli asset Flutter del client all'interno
; di 'data/flutter_assets/assets/bin/ac_backend.exe'. Non aggiungerlo separatamente
; in questo installer per evitare ridondanze e path hardcoded incorretti verso 'dist/'.

[Setup]
AppId={{8B2F3D9A-C1A2-4015-896B-4198305A170F}}
AppName=AcPlanner
AppVersion=1.0.0
AppPublisher=AcPlanner Team
DefaultDirName={localappdata}\Programs\AcPlanner
DefaultGroupName=AcPlanner
OutputBaseFilename=AcPlanner-Setup-1.0.0
Compression=lzma
SolidCompression=yes
WizardStyle=modern
OutputDir=Output
DisableProgramGroupPage=yes
ChangesAssociations=yes
PrivilegesRequired=lowest
CloseApplications=yes
CloseApplicationsFilter=ac_planner.exe,ac_backend.exe

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; Copia dell'eseguibile principale Flutter
Source: "..\build\windows\x64\runner\Release\ac_planner.exe"; DestDir: "{app}"; Flags: ignoreversion

; Copia ricorsiva di tutti gli asset, DLL e cartelle accessorie (incluso il backend embedded)
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "ac_planner.exe"

; Copia dell'installer del VC++ Redistributable nella cartella temporanea per l'installazione offline
Source: "vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall

[Icons]
; Shortcut nel menu Start
Name: "{group}\AcPlanner"; Filename: "{app}\ac_planner.exe"

; Shortcut sul Desktop (opzionale tramite Task)
Name: "{autodesktop}\AcPlanner"; Filename: "{app}\ac_planner.exe"; Tasks: desktopicon

[Run]
; Installazione silenziosa del VC++ Redistributable prima dell'avvio, se mancante
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; Check: not IsVCInstalled; StatusMsg: "Installazione dei componenti di sistema richiesti (Microsoft Visual C++ Redistributable)..."

; Avvio dell'applicazione a fine installazione
Filename: "{app}\ac_planner.exe"; Description: "{cm:LaunchProgram,AcPlanner}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
; Chiusura forzata dei processi all'avvio della disinstallazione
Filename: "taskkill"; Parameters: "/F /IM ac_planner.exe"; RunOnceId: "KillPlanner"; Flags: runhidden
Filename: "taskkill"; Parameters: "/F /IM ac_backend.exe"; RunOnceId: "KillBackend"; Flags: runhidden

[UninstallDelete]
; Pulizia dei file estratti a runtime in AppData
Type: filesandordirs; Name: "{userappdata}\com.example\ac_planner"

[Code]
function IsVCInstalled: Boolean;
var
  Installed: Cardinal;
begin
  Result := False;
  // Controllo registro (32-bit / WOW64 redirect)
  if RegQueryDWordValue(HKEY_LOCAL_MACHINE, 'SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64', 'Installed', Installed) then
  begin
    Result := (Installed = 1);
  end;
  // Controllo registro reale 64-bit se l'OS è a 64-bit
  if not Result and IsWin64 then
  begin
    if RegQueryDWordValue(HKLM64, 'SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64', 'Installed', Installed) then
    begin
      Result := (Installed = 1);
    end;
  end;
end;

