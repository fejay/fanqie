#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <iterator>
#include <string>

#include "flutter_window.h"
#include "utils.h"

namespace {

// fs.dll 与 exe 放在同一目录，不能依赖工作目录（快捷方式启动时可能任意）
std::wstring GetExecutableDir() {
  wchar_t path[MAX_PATH] = {0};
  const DWORD length =
      ::GetModuleFileNameW(nullptr, path, static_cast<DWORD>(std::size(path)));
  if (length == 0 || length >= MAX_PATH) return std::wstring();
  std::wstring full(path, length);
  const size_t slash = full.find_last_of(L"\\/");
  return slash == std::wstring::npos ? std::wstring() : full.substr(0, slash);
}

// 启动时仅加载 fs.dll，不调用其导出函数；句柄一直持有到进程退出，避免被卸载
void LoadFsModule() {
  const std::wstring dir = GetExecutableDir();
  if (dir.empty()) return;

  const std::wstring dll_path = dir + L"\\fs.dll";
  HMODULE module = ::LoadLibraryW(dll_path.c_str());
  if (module == nullptr) return;

  // 故意不 FreeLibrary：保留引用，模块在进程生命周期内常驻
  static HMODULE loaded = module;
  (void)loaded;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // fs.dll 为 Go 编译的动态库：加载必须发生在主线程且早于 Flutter 初始化，
  // 放到工作线程里加载会在 Go 运行时初始化阶段直接崩溃（0xC0000005）
  LoadFsModule();

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"fanqie_uploader", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
