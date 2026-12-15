#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "profile_instance.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Declared before the engine/window: the lease outlives both, and no
  // duplicate gets as far as opening Dart stores, including during startup.
  chrono_profile::Instance profile;
  const auto state = profile.Acquire();
  if (state == chrono_profile::Instance::State::kError) {
    ::OutputDebugStringW(L"CHRONO: unable to secure the data directory.\n");
    return EXIT_FAILURE;
  }
  if (state != chrono_profile::Instance::State::kPrimary) {
    ::OutputDebugStringW(L"CHRONO: this profile is already open.\n");
    return EXIT_SUCCESS;
  }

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
  if (!window.Create(L"CHRONO - Clock & Calendar", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  const bool ok = profile.Run(window.GetHandle(), [&window]() {
    window.NotifyProfileActivation();
  });

  ::CoUninitialize();
  return ok ? EXIT_SUCCESS : EXIT_FAILURE;
}
