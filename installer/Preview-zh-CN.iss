; Separate user installation. Never install the unsigned preview over the trusted edition.
[Setup]
AppId=KazenloPreview016
AppName=Kazenlo 测试版
AppVersion=0.1.6
AppVerName=Kazenlo 0.1.6 未签名测试版
AppPublisher=kurumiZafkiel12
AppPublisherURL=https://github.com/kurumiZafkiel12/Kazenlo
AppSupportURL=https://github.com/kurumiZafkiel12/Kazenlo/issues
DefaultDirName={localappdata}\Programs\Kazenlo-Preview
DefaultGroupName=Kazenlo 测试版
DisableProgramGroupPage=yes
DisableDirPage=yes
DisableWelcomePage=no
UsePreviousAppDir=no
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputBaseFilename=Kazenlo-0.1.6-windows-x64-setup-zh-CN-unsigned-test
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\Kazenlo.exe
UninstallDisplayName=Kazenlo 测试版 0.1.6
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
ShowLanguageDialog=no
UsePreviousLanguage=no
AllowCancelDuringInstall=yes

[Languages]
Name: "zhCN"; MessagesFile: "{#LangPath}"

[Messages]
WelcomeLabel1=欢迎安装 Kazenlo 0.1.6
WelcomeLabel2=这是 Windows 64 位未签名测试版，内置 AvenRoute 0.1.9。仅为当前用户安装，无需管理员权限。%n%n安装后，请导入配置或订阅，启动内核，再按概览中的地址为浏览器或应用设置代理。默认示例仅直连。%n%n此版本不启用系统代理、TUN 或内核自动更新。
FinishedHeadingLabel=Kazenlo 安装完成
FinishedLabel=您可以从开始菜单启动 Kazenlo 测试版。%n%n使用时请以概览中显示的实际代理地址为准。
ConfirmUninstall=确定卸载 Kazenlo 测试版吗？%n%n您的配置和订阅将保留在当前用户的 Kazenlo-Test 数据目录中。
UninstalledAll=Kazenlo 测试版已卸载。用户配置已保留。

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "快捷方式"

[Files]
Source: "{#BundlePath}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Kazenlo 测试版"; Filename: "{app}\Kazenlo.exe"; WorkingDir: "{app}"
Name: "{group}\卸载 Kazenlo 测试版"; Filename: "{uninstallexe}"
Name: "{userdesktop}\Kazenlo 测试版"; Filename: "{app}\Kazenlo.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\Kazenlo.exe"; Description: "启动 Kazenlo 测试版"; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent

[Code]
function InitializeSetup(): Boolean;
begin
  Result := not IsAdmin;
  if not Result then
    SuppressibleMsgBox('请使用普通用户权限运行此安装程序。', mbError, MB_OK, IDOK);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  if CompareText(ExpandConstant('{app}'), ExpandConstant('{localappdata}\Programs\Kazenlo-Preview')) <> 0 then
    Result := '请使用测试版专用安装目录。'
  else if DirExists(ExpandConstant('{app}')) and
      not RegKeyExists(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Uninstall\KazenloPreview016_is1') then
    Result := '测试版目录已存在，请先备份并移走原目录，再重新安装。';
end;
