; 番茄小说批量上传 - Windows 安装包脚本
; 打包内容：Flutter 桌面应用 + 内嵌 Node 引擎（含 runtime/node.exe）
; 不打包登录态 profile（engine\data 运行时生成）

#define AppName "番茄小说批量上传"
#define AppNameEn "FanqieUploader"
; 版本号可被命令行覆盖，便于 CI 按 tag 打包：iscc /DAppVersion=1.2.3 packaging\fanqie.iss
#ifndef AppVersion
  #define AppVersion "1.0.18"
#endif
#define ReleaseDir "..\build\windows\x64\runner\Release"
#define EngineDir "..\engine"

[Setup]
AppId={{8F5A2E1C-7D4B-4E3A-9C6F-1B2D8A4E5F70}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
DefaultDirName={autopf}\{#AppNameEn}
DefaultGroupName={#AppName}
UninstallDisplayName={#AppName}
UninstallDisplayIcon={app}\fanqie_uploader.exe
OutputDir=..\dist
OutputBaseFilename=FanqieUploader-Setup-{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ShowLanguageDialog=no
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=commandline
DisableProgramGroupPage=yes

[Languages]
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: checkedonce

[Files]
; Flutter 应用主体
Source: "{#ReleaseDir}\fanqie_uploader.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ReleaseDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ReleaseDir}\native_assets.json"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
; 启动时加载的原生模块（main.cpp 调用其 EntryPoint 导出）
Source: "{#ReleaseDir}\fs.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ReleaseDir}\data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs
; 引擎脚本
Source: "{#EngineDir}\server.js"; DestDir: "{app}\engine"; Flags: ignoreversion
Source: "{#EngineDir}\fanqie.js"; DestDir: "{app}\engine"; Flags: ignoreversion
Source: "{#EngineDir}\browser.js"; DestDir: "{app}\engine"; Flags: ignoreversion
Source: "{#EngineDir}\chapters.js"; DestDir: "{app}\engine"; Flags: ignoreversion
Source: "{#EngineDir}\job.js"; DestDir: "{app}\engine"; Flags: ignoreversion
Source: "{#EngineDir}\config.js"; DestDir: "{app}\engine"; Flags: ignoreversion
Source: "{#EngineDir}\package.json"; DestDir: "{app}\engine"; Flags: ignoreversion
Source: "{#EngineDir}\package-lock.json"; DestDir: "{app}\engine"; Flags: ignoreversion
; 引擎依赖与内嵌 Node 运行时
Source: "{#EngineDir}\node_modules\*"; DestDir: "{app}\engine\node_modules"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#EngineDir}\runtime\node.exe"; DestDir: "{app}\engine\runtime"; Flags: ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\fanqie_uploader.exe"
Name: "{group}\卸载 {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\fanqie_uploader.exe"; Tasks: desktopicon
; 开机自启：应用内开关优先用 COM(IShellLink) 在进程内生成 .lnk 写入「启动」文件夹，
; 此模板仅作为 COM 不可用时的复制兜底；全程不碰注册表 Run 项（杀软持久化启发式重灾区）
Name: "{app}\autostart.lnk"; Filename: "{app}\fanqie_uploader.exe"; WorkingDir: "{app}"

[Run]
; 安装向导由管理员运行，但首次启动必须以普通用户身份打开，
; 否则应用内“开机自启”会写进管理员账号的注册表，日常用户登录后不生效
Filename: "{app}\fanqie_uploader.exe"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent runasoriginaluser

[UninstallDelete]
; 删除运行时生成的日志与临时文件（保留登录态 profile 由引擎自行清理，此处不动 data）
Type: filesandordirs; Name: "{app}\engine\engine.log"
; 清理开机自启快捷方式：当前用户 + 所有用户（1.0.14 起提权场景会写双份）
Type: files; Name: "{userstartup}\FanqieUploader.lnk"
Type: files; Name: "{commonstartup}\FanqieUploader.lnk"

[Messages]
WelcomeLabel2=这将安装［name］ {version} 到你的电脑。%n%n该工具用于向番茄小说作家后台批量上传章节，内含本地引擎与浏览器自动化组件，无需额外安装 Node.js。%n%n建议关闭正在运行的应用后继续。

[Code]
procedure CurStepChanged(CurStep: TSetupStep);
begin
  // 1.0.12 及更早版本把自启写在注册表 Run 项，改用「启动」文件夹快捷方式后清掉旧项，
  // 避免同一程序被拉起两次，也避免残留项被安全软件当成可疑持久化
  if CurStep = ssPostInstall then
  begin
    RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', 'FanqieUploader');
    RegDeleteValue(HKLM, 'Software\Microsoft\Windows\CurrentVersion\Run', 'FanqieUploader');
  end;
end;
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  // 清理应用内“开机自动启动”写入的 Run 项（当前用户 + 所有用户），
  // 避免卸载后每次登录都去找已删除的 exe
  if CurUninstallStep = usPostUninstall then
  begin
    RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', 'FanqieUploader');
    RegDeleteValue(HKLM, 'Software\Microsoft\Windows\CurrentVersion\Run', 'FanqieUploader');
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
  Script: String;
begin
  Result := '';
  // 覆盖安装前结束仍在运行的旧实例：主程序 + 带 --watchdog-app 标记的本应用引擎进程
  // （旧版本退出时若引擎成了孤儿进程，会锁住引擎目录导致 MoveFile 拒绝访问）
  Script :=
    '$procs = Get-CimInstance Win32_Process | Where-Object { ' +
    '$_.Name -eq ''fanqie_uploader.exe'' -or ($_.Name -eq ''node.exe'' -and $_.CommandLine -match ''--watchdog-app'') }; ' +
    'foreach ($p in $procs) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }; ' +
    'Start-Sleep -Milliseconds 800';
  Exec('powershell.exe',
    '-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "' + Script + '"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
end;

function InitializeUninstall(): Boolean;
var
  ResultCode: Integer;
  Script: String;
begin
  Result := True;
  // 卸载开始前（删文件之前）结束仍在运行的本应用实例：主程序 + 引擎。
  // 否则 exe 被占用，Inno Setup 会静默跳过被锁文件却仍提示"卸载成功"，
  // 导致文件残留。[UninstallRun] 在删文件之后执行，时机太晚，故放这里。
  // 杀完后轮询等待主进程真正退出、句柄释放，最多 3 秒。
  Script :=
    '$procs = Get-CimInstance Win32_Process | Where-Object { ' +
    '$_.Name -eq ''fanqie_uploader.exe'' -or ($_.Name -eq ''node.exe'' -and $_.CommandLine -match ''--watchdog-app'') }; ' +
    'foreach ($p in $procs) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }; ' +
    'for ($i = 0; $i -lt 30; $i++) { ' +
    '$still = Get-Process -Name fanqie_uploader -ErrorAction SilentlyContinue; ' +
    'if (-not $still) { break }; Start-Sleep -Milliseconds 100 }; ' +
    'Start-Sleep -Milliseconds 300';
  Exec('powershell.exe',
    '-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "' + Script + '"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
end;

