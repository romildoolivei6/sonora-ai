; Instalador do Sonora AI para Windows. Instala só para o usuário atual, sem pedir senha de administrador.
#define Nome "Sonora AI"
[Setup]
AppId={{6E0B7C0E-7B0B-4E57-9B8C-5D0A5A0E2F11}
AppName={#Nome}
AppVersion={#Versao}
AppVerName={#Nome} {#Versao}
AppPublisher=Sonora AI
AppPublisherURL=https://github.com/romildoolivei6/sonora-ai
DefaultDirName={autopf}\{#Nome}
DefaultGroupName={#Nome}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.18362
OutputDir={#Saida}
OutputBaseFilename=SonoraAI-{#Versao}-Setup
SetupIconFile=..\app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\SonoraAI.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
AppMutex=Local\SonoraAI
[Languages]
Name: "pt"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"
[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
[InstallDelete]
Type: filesandordirs; Name: "{app}\motores"
[Files]
Source: "{#Pasta}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs
[Icons]
Name: "{autoprograms}\{#Nome}"; Filename: "{app}\SonoraAI.exe"
Name: "{autodesktop}\{#Nome}"; Filename: "{app}\SonoraAI.exe"; Tasks: desktopicon
[Run]
Filename: "{app}\SonoraAI.exe"; Description: "{cm:LaunchProgram,{#Nome}}"; Flags: nowait postinstall skipifsilent
[Code]
procedure CurUninstallStepChanged(Step: TUninstallStep);
begin
  if (Step = usPostUninstall) and DirExists(ExpandConstant('{localappdata}\Sonora AI')) and not UninstallSilent then
    if MsgBox('Apagar também suas músicas, conversas e os modelos de IA baixados?' + #13#10 + 'Isso libera vários GB e não pode ser desfeito.', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
      DelTree(ExpandConstant('{localappdata}\Sonora AI'), True, True, True);
end;
