#ifndef RUNNER_TRAY_ICON_H_
#define RUNNER_TRAY_ICON_H_

#include <windows.h>
#include <shellapi.h>

#include <functional>
#include <string>

// 系统托盘图标：关闭窗口后程序驻留于此，双击恢复窗口，右键弹出菜单
class TrayIcon {
 public:
  enum Command {
    kCommandShow = 1,
    kCommandExit = 2,
  };

  TrayIcon() = default;
  ~TrayIcon();

  TrayIcon(const TrayIcon&) = delete;
  TrayIcon& operator=(const TrayIcon&) = delete;

  bool Create(HWND window,
              UINT callback_message,
              std::function<void(int)> on_command);
  void Destroy();

  // 返回 true 表示该消息属于托盘，已被处理
  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

  // 首次隐藏窗口时冒个气泡，避免用户以为程序退出了
  void ShowBalloon(const std::wstring& title, const std::wstring& text);

 private:
  void ShowContextMenu();

  HWND window_ = nullptr;
  UINT callback_message_ = 0;
  UINT taskbar_created_message_ = 0;
  HICON icon_ = nullptr;
  bool added_ = false;
  std::function<void(int)> on_command_;
  NOTIFYICONDATAW data_ = {};
};

#endif  // RUNNER_TRAY_ICON_H_
