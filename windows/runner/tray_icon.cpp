#include "tray_icon.h"

#include "resource.h"

namespace {
constexpr UINT kTrayIconId = 1;
}  // namespace

TrayIcon::~TrayIcon() {
  Destroy();
}

bool TrayIcon::Create(HWND window,
                      UINT callback_message,
                      std::function<void(int)> on_command) {
  window_ = window;
  callback_message_ = callback_message;
  on_command_ = std::move(on_command);

  // 资源管理器重启后系统会广播 TaskbarCreated，用它重新挂图标
  taskbar_created_message_ = RegisterWindowMessageW(L"TaskbarCreated");

  icon_ = static_cast<HICON>(LoadImageW(
      GetModuleHandle(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON),
      LR_DEFAULTCOLOR));
  if (icon_ == nullptr) {
    return false;
  }

  data_.cbSize = sizeof(NOTIFYICONDATAW);
  data_.hWnd = window_;
  data_.uID = kTrayIconId;
  data_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  data_.uCallbackMessage = callback_message_;
  data_.hIcon = icon_;
  lstrcpynW(data_.szTip, L"番茄小说批量上传 - 双击打开窗口",
            ARRAYSIZE(data_.szTip));

  added_ = Shell_NotifyIconW(NIM_ADD, &data_) != FALSE;
  return added_;
}

void TrayIcon::Destroy() {
  if (added_) {
    Shell_NotifyIconW(NIM_DELETE, &data_);
    added_ = false;
  }
  if (icon_ != nullptr) {
    DestroyIcon(icon_);
    icon_ = nullptr;
  }
}

bool TrayIcon::HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  if (taskbar_created_message_ != 0 && message == taskbar_created_message_) {
    added_ = Shell_NotifyIconW(NIM_ADD, &data_) != FALSE;
    return true;
  }
  if (message != callback_message_) {
    return false;
  }

  switch (LOWORD(lparam)) {
    case WM_LBUTTONUP:
    case WM_LBUTTONDBLCLK:
      if (on_command_) {
        on_command_(kCommandShow);
      }
      break;
    case WM_RBUTTONUP:
    case WM_CONTEXTMENU:
      ShowContextMenu();
      break;
    default:
      break;
  }
  return true;
}

void TrayIcon::ShowContextMenu() {
  HMENU menu = CreatePopupMenu();
  if (menu == nullptr) {
    return;
  }
  AppendMenuW(menu, MF_STRING, kCommandShow, L"显示主窗口");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kCommandExit, L"退出程序");

  SetForegroundWindow(window_);
  POINT cursor{};
  GetCursorPos(&cursor);
  const int command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
                                     cursor.x, cursor.y, 0, window_, nullptr);
  DestroyMenu(menu);
  // 菜单关闭后补一条空消息，否则下一次点击可能被吞掉（Win32 托盘老坑）
  PostMessageW(window_, WM_NULL, 0, 0);

  if (command != 0 && on_command_) {
    on_command_(command);
  }
}

void TrayIcon::ShowBalloon(const std::wstring& title,
                           const std::wstring& text) {
  if (!added_) {
    return;
  }
  data_.uFlags = NIF_INFO;
  data_.dwInfoFlags = NIIF_INFO;
  lstrcpynW(data_.szInfoTitle, title.c_str(), ARRAYSIZE(data_.szInfoTitle));
  lstrcpynW(data_.szInfo, text.c_str(), ARRAYSIZE(data_.szInfo));
  Shell_NotifyIconW(NIM_MODIFY, &data_);
}
