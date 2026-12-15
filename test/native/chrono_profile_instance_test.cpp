// Separate Win32 contract test, not run by "flutter test". Run the sibling
// PowerShell harness from an x64 Visual Studio developer shell. Every child
// runs on a new, never switched-to desktop with synthetic profile directories.
#include "profile_instance.h"

#include <array>
#include <cstdio>
#include <string>

namespace {

using Instance = chrono_profile::Instance;
using State = Instance::State;
constexpr DWORD kWait = 12000;
constexpr DWORD kPrimary = 31;
constexpr DWORD kBusy = 32;
constexpr DWORD kNotified = 33;
constexpr DWORD kCrash = 34;
constexpr DWORD kFailure = 99;
constexpr int kRacers = 6;
int checks = 0;
int failures = 0;
std::wstring desktop;
std::wstring root;

void Check(bool ok, const char* message) {
  ++checks;
  if (!ok) {
    ++failures;
    std::fprintf(stderr, "FAIL: %s (win32=%lu)\n", message, GetLastError());
  }
}

struct Handle {
  HANDLE value = nullptr;
  ~Handle() {
    if (value) CloseHandle(value);
  }
  Handle() = default;
  Handle(const Handle&) = delete;
  Handle& operator=(const Handle&) = delete;
};

enum class Package { kMain, kCopy, kNoAot };

struct Child {
  Handle thread;
  Handle process;

  bool Start(const std::wstring& mode, Package package = Package::kMain) {
    const auto subdir = package == Package::kMain ? L"\\"
                        : package == Package::kCopy ? L"\\other\\"
                                                   : L"\\debug\\";
    const auto exe = root + subdir + L"profile_test.exe";
    std::wstring cmd = L"\"" + exe + L"\" " + mode + L" " + desktop;
    STARTUPINFOW start{};
    start.cb = sizeof(start);
    start.lpDesktop = desktop.data();
    PROCESS_INFORMATION info{};
    if (!CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE,
                        CREATE_NO_WINDOW, nullptr, root.c_str(), &start,
                        &info)) {
      return false;
    }
    process.value = info.hProcess;
    thread.value = info.hThread;
    return true;
  }

  DWORD Finish() {
    if (!process.value || WaitForSingleObject(process.value, kWait) !=
                              WAIT_OBJECT_0) {
      return kFailure;
    }
    DWORD status = kFailure;
    GetExitCodeProcess(process.value, &status);
    return status;
  }
};

std::wstring Key(const std::wstring& name) {
  return L"Local\\" + desktop + L"." + name;
}

struct Event : Handle {
  bool Create(const std::wstring& name, bool manual = false) {
    value = CreateEventW(nullptr, manual, FALSE, Key(name).c_str());
    return value && GetLastError() != ERROR_ALREADY_EXISTS;
  }
  bool Open(const std::wstring& name) {
    value = OpenEventW(SYNCHRONIZE | EVENT_MODIFY_STATE, FALSE,
                       Key(name).c_str());
    return value != nullptr;
  }
  bool Signal() const { return SetEvent(value) != FALSE; }
  bool Wait(DWORD timeout = kWait) const {
    return WaitForSingleObject(value, timeout) == WAIT_OBJECT_0;
  }
};

DWORD Code(State state) {
  switch (state) {
    case State::kPrimary: return kPrimary;
    case State::kBusy: return kBusy;
    case State::kNotified: return kNotified;
    default: return kFailure;
  }
}

Event* exit_requested = nullptr;
ULONGLONG deadline = 0;

// Stay on our own isolated desktop; cross-desktop thread messages are
// intentionally not used. Timer dispatch also exercises the real pump.
void CALLBACK CheckExit(HWND, UINT, UINT_PTR, DWORD) {
  if (exit_requested->Wait(0) || GetTickCount64() > deadline) PostQuitMessage(0);
}

DWORD Worker(const std::wstring& mode) {
  Instance instance;
  if (mode == L"probe") return Code(instance.Acquire());
  if (mode.rfind(L"race", 0) == 0) {
    Event start, ready, close;
    if (!start.Open(L"go") || !ready.Open(mode) || !close.Open(L"close") ||
        !start.Wait()) {
      return kFailure;
    }
    const auto code = Code(instance.Acquire());
    if (!ready.Signal() || !close.Wait()) return kFailure;
    return code;
  }

  Event ready, activated, stop;
  if (!ready.Open(L"ready") || !activated.Open(L"activated") ||
      !stop.Open(L"stop") ||
      instance.Acquire() != State::kPrimary ||
      instance.Acquire() != State::kError) {
    return kFailure;
  }
  // This hidden, child-owned HWND is never shown. A notification increments
  // our test signal instead of touching the foreground or any actual app.
  HWND test = CreateWindowExW(0, L"STATIC", L"CHRONO isolated fixture",
                              WS_POPUP, 0, 0, 32, 32, nullptr, nullptr,
                              GetModuleHandleW(nullptr), nullptr);
  if (!test) return kFailure;
  exit_requested = &stop;
  deadline = GetTickCount64() + 30000;
  const UINT_PTR timeout = SetTimer(nullptr, 0, 20, CheckExit);
  if (!timeout || !ready.Signal()) return kFailure;
  if (mode == L"stale-window") DestroyWindow(test);
  const auto ok = instance.Run(mode == L"no-window" ? nullptr : test, [&]() {
    if (mode == L"crash") {
      // Deliberately bypass all C++ destructors in this test child only.
      ExitProcess(kCrash);
    }
    activated.Signal();
  });
  KillTimer(nullptr, timeout);
  if (mode != L"stale-window") DestroyWindow(test);
  return ok ? kPrimary : kFailure;
}

bool SetLocal(const wchar_t* value) {
  return SetEnvironmentVariableW(L"LOCALAPPDATA", value) != FALSE;
}

DWORD Probe(Package package = Package::kMain) {
  Child child;
  return child.Start(L"probe", package) ? child.Finish() : kFailure;
}

void TestInstance() {
  const auto alpha = root + L"\\profiles\\alpha";
  const auto beta = root + L"\\profiles\\beta";
  Event ready, activated, stop;
  Check(ready.Create(L"ready") && activated.Create(L"activated") &&
            stop.Create(L"stop"), "events");
  Check(SetLocal(alpha.c_str()), "set child-only local path");
  Child owner;
  if (!owner.Start(L"owner") || !ready.Wait()) {
    Check(false, "start holder on isolated desktop");
    return;
  }

  Check(WaitForSingleObject(owner.process.value, 0) == WAIT_TIMEOUT,
        "primary stays live after initialization");
  // Our parent is on a different desktop: lease still blocks the second
  // writer, but the test desktop's activation must not escape its scope.
  {
    Instance local;
    Check(local.Acquire() == State::kBusy, "cross-desktop: busy, not notified");
    Check(!local.Run(nullptr, {}), "duplicate cannot run owner's message loop");
  }

  Check(Probe() == kNotified && activated.Wait(), "normal double click");
  Check(Probe(Package::kCopy) == kBusy && !activated.Wait(0), "other release: busy only");
  Check(SetLocal(beta.c_str()) && Probe() == kPrimary,
        "another profile proceeds independently");
  Check(SetLocal(nullptr) && Probe() == kNotified && activated.Wait(),
        "absent LOCALAPPDATA falls back to same temp directory as Dart");
  Check(SetLocal(L".\\PROFILES/ALPHA/../alpha/") &&
            Probe() == kNotified && activated.Wait(),
        "relative, case, separators and dot segments normalize");

  const auto folder = alpha + L"\\clock_calendar_app";
  Check(GetFileAttributesW(folder.c_str()) == INVALID_FILE_ATTRIBUTES,
        "lease did not create data directory");
  Check(CreateDirectoryW(folder.c_str(), nullptr) != FALSE,
        "test simulates application's first creation");
  Check(SetLocal(alpha.c_str()) && Probe() == kNotified && activated.Wait(),
        "same lease before/after first creation");
  Check(stop.Signal() &&
            owner.Finish() == kPrimary,
        "graceful native close");
  Check(Probe() == kPrimary, "graceful close releases lease");
  Check(Probe(Package::kCopy) == kPrimary,
        "second deployment can launch after the first closes");

  Child crash;
  Check(crash.Start(L"crash") && ready.Wait(), "start crash-only child");
  {
    Instance duplicate;
    Check(duplicate.Acquire() == State::kBusy, "hold other mutex handle");
    Check(Probe() == kNotified && crash.Finish() == kCrash,
          "test process exited without destructor");
    Check(Probe() == kPrimary, "abandoned lease recovered with live handle");
  }

  Child no_window;
  Check(no_window.Start(L"no-window") && ready.Wait(),
        "start with unavailable window");
  Check(Probe() == kNotified && !activated.Wait(150),
        "no callback when owner has no eligible HWND");
  Check(stop.Signal() &&
            no_window.Finish() == kPrimary,
        "no-window holder exits without activation");

  Child stale;
  Check(stale.Start(L"stale-window") && ready.Wait(), "start stale-HWND case");
  Check(Probe() == kNotified && !activated.Wait(150),
        "destroyed HWND cannot receive activation");
  Check(stop.Signal() && stale.Finish() == kPrimary,
        "stale-HWND case exits gracefully");

  Child debug;
  Check(debug.Start(L"owner", Package::kNoAot) && ready.Wait(),
        "start no-AOT holder");
  Check(Probe(Package::kNoAot) == kBusy && Probe() == kBusy,
        "no-AOT still locks but cannot activate");
  Check(stop.Signal() && debug.Finish() == kPrimary,
        "message pump works without a restore event");

  // Changing the synthetic app.so metadata must disable activation, not the
  // single-writer guarantee. The harness never opens real package binaries.
  Child changed;
  Check(changed.Start(L"owner") && ready.Wait(), "start package-change fixture");
  const auto sample = root + L"\\data\\app.so";
  HANDLE dummy = CreateFileW(sample.c_str(), FILE_APPEND_DATA | GENERIC_READ,
                             FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                             FILE_ATTRIBUTE_NORMAL, nullptr);
  DWORD bytes = 0;
  Check(dummy != INVALID_HANDLE_VALUE && GetFileSize(dummy, nullptr) == 0 &&
            WriteFile(dummy, "fixture", 7, &bytes, nullptr) && bytes == 7,
        "grow empty dummy in scratch directory only");
  if (dummy != INVALID_HANDLE_VALUE) CloseHandle(dummy);
  Check(Probe() == kBusy && !activated.Wait(0), "same path, updated bundle");
  Check(stop.Signal() &&
            changed.Finish() == kPrimary,
        "older holder left intact");
}

void TestRace() {
  const auto multi = root + L"\\profiles\\\u7532";
  Check(SetLocal(multi.c_str()), "Unicode profile");
  Event start, close;
  Check(start.Create(L"go", true) && close.Create(L"close", true),
        "race barriers");
  std::array<Child, kRacers> children;
  std::array<Event, kRacers> ready;
  std::array<HANDLE, kRacers> acquired{};
  for (int i = 0; i < kRacers; ++i) {
    const auto name = L"race" + std::to_wstring(i);
    Check(ready[i].Create(name) && children[i].Start(name), "start challenger");
    acquired[i] = ready[i].value;
  }
  Check(start.Signal(), "start simultaneously");
  Check(WaitForMultipleObjects(kRacers, acquired.data(), TRUE, kWait) ==
            WAIT_OBJECT_0,
        "all contenders reported before release");
  Check(close.Signal(), "release all contenders");
  int holders = 0;
  int duplicates = 0;
  for (auto& child : children) {
    const auto exit = child.Finish();
    if (exit == kPrimary) ++holders;
    if (exit == kBusy || exit == kNotified) ++duplicates;
  }
  Check(holders == 1 && duplicates == kRacers - 1, "exactly one writer");
  Check(Probe() == kPrimary, "lease available after race");
}

}  // namespace

int wmain(int argc, wchar_t** argv) {
  wchar_t cwd[32768]{};
  if (!GetCurrentDirectoryW(32768, cwd)) return kFailure;
  root = cwd;
  if (root.find(L"\\chrono-profile-test-") == std::wstring::npos ||
      GetFileAttributesW(L".chrono-test-only") == INVALID_FILE_ATTRIBUTES) {
    return kFailure;
  }
  if (argc == 3) {
    desktop = argv[2];
    return static_cast<int>(Worker(argv[1]));
  }
  if (argc != 1) return kFailure;
  desktop = L"ChronoProfileTest" + std::to_wstring(GetCurrentProcessId());
  HDESK desk = CreateDesktopW(desktop.c_str(), nullptr, nullptr, 0,
                             DESKTOP_CREATEWINDOW | DESKTOP_READOBJECTS |
                                 DESKTOP_WRITEOBJECTS | DESKTOP_ENUMERATE,
                             nullptr);
  if (!desk) {
    std::fprintf(stderr, "CreateDesktopW failed: %lu\n", GetLastError());
    return kFailure;
  }
  TestInstance();
  TestRace();
  Check(CloseDesktop(desk) != FALSE, "close isolated desktop");
  std::printf("CHRONO_INSTANCE checks=%d failures=%d race=%d\n",
              checks, failures, kRacers);
  return failures ? 1 : 0;
}
