#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

bool prepare_trusted_runtime();
extern bool readOnlyMode;

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
#ifdef _DEBUG
  if (wcscmp(command_line, L"--test-protected-migration")==0) {
    return prepare_trusted_runtime() ? EXIT_SUCCESS : EXIT_FAILURE;
  }
#endif
  if (!prepare_trusted_runtime()) {
#ifdef KAZENLO_PORTABLE_TEST
    MessageBoxW(nullptr, L"请以普通权限启动未签名测试版，并检查解压后的文件是否完整。", L"Kazenlo", MB_ICONERROR);
#else
    MessageBoxW(nullptr, L"文件被修改或来源不可信，请检查签名和安装位置。", L"Kazenlo", MB_ICONERROR);
#endif
    return EXIT_FAILURE;
  }
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  if (readOnlyMode) command_line_arguments.emplace_back("--readonly");
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1160, 760);
#ifdef KAZENLO_PORTABLE_TEST
  const wchar_t* title = L"Kazenlo 0.1.6 · 未签名测试版";
#elif defined(KAZENLO_DEV_TRUST)
  const wchar_t* title = L"Kazenlo · DEV TRUST — 未校验来源";
#else
  const wchar_t* title = L"Kazenlo";
#endif
  if (!window.Create(title, origin, size)) {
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
