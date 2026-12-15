#include "profile_instance.h"

#include <bcrypt.h>

#include <algorithm>
#include <cstdint>
#include <string>

namespace chrono_profile {
namespace {

constexpr DWORD kCapacity = 32768;
constexpr DWORD kSharing = FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE;
constexpr wchar_t kScope[] = L"Local\\CHRONO.ClockCalendarApp.v1.";

// Use the same Windows fallback as dart:io Directory.systemTemp, not APPDATA
// or the working directory. An empty variable and a missing one are distinct.
std::wstring DataPath() {
  std::wstring base(kCapacity, L'\0');
  SetLastError(ERROR_SUCCESS);
  DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", base.data(), kCapacity);
  if (n == 0) {
    const DWORD code = GetLastError();
    if (code == ERROR_ENVVAR_NOT_FOUND) {
      n = GetTempPathW(kCapacity, base.data());
      if (!n || n >= kCapacity) return {};
      if (base[n - 1] == L'\\') --n;
    } else if (code != ERROR_SUCCESS) {
      return {};
    }
  }
  if (n >= kCapacity) return {};
  base.resize(n);
  base += L"\\clock_calendar_app";
  std::replace(base.begin(), base.end(), L'/', L'\\');
  std::wstring absolute(kCapacity, L'\0');
  n = GetFullPathNameW(base.c_str(), kCapacity, absolute.data(), nullptr);
  if (!n || n >= kCapacity) return {};
  absolute.resize(n);
  return absolute;
}

std::wstring Fold(const std::wstring& value) {
  if (value.empty()) return {};
  const int n = LCMapStringEx(LOCALE_NAME_INVARIANT, LCMAP_UPPERCASE,
                              value.data(), static_cast<int>(value.size()),
                              nullptr, 0, nullptr, nullptr, 0);
  if (n <= 0) return {};
  std::wstring result(n, L'\0');
  if (!LCMapStringEx(LOCALE_NAME_INVARIANT, LCMAP_UPPERCASE, value.data(),
                     static_cast<int>(value.size()), result.data(), n, nullptr,
                     nullptr, 0)) {
    return {};
  }
  return result;
}

std::wstring DosName(const std::wstring& path) {
  if (path.rfind(L"\\\\?\\UNC\\", 0) == 0) return L"\\\\" + path.substr(8);
  if (path.rfind(L"\\\\?\\", 0) == 0) return path.substr(4);
  return path;
}

// Resolve junctions and short names on ordinary local drives. On first launch
// the app folder may not exist, so canonicalize the nearest existing ancestor.
// Do not create directories, open data files or probe remote shares.
std::wstring Profile() {
  const auto path = DosName(DataPath());
  if (path.empty()) return {};
  if (path.size() < 3 || path[1] != L':' || path[2] != L'\\' ||
      GetDriveTypeW(path.substr(0, 3).c_str()) != DRIVE_FIXED) {
    return Fold(path);
  }
  auto end = path.size();
  while (end > 2 && end != std::wstring::npos) {
    const auto candidate = L"\\\\?\\" + path.substr(0, end);
    HANDLE directory = CreateFileW(candidate.c_str(), FILE_READ_ATTRIBUTES,
                                   kSharing, nullptr, OPEN_EXISTING,
                                   FILE_FLAG_BACKUP_SEMANTICS, nullptr);
    if (directory != INVALID_HANDLE_VALUE) {
      std::wstring final_name(kCapacity, L'\0');
      const DWORD n = GetFinalPathNameByHandleW(
          directory, final_name.data(), kCapacity, FILE_NAME_NORMALIZED);
      CloseHandle(directory);
      if (!n || n >= kCapacity) return {};
      final_name.resize(n);
      return Fold(DosName(final_name) + path.substr(end));
    }
    const auto error = GetLastError();
    if (error != ERROR_FILE_NOT_FOUND && error != ERROR_PATH_NOT_FOUND) {
      return {};
    }
    end = path.rfind(L'\\', end - 1);
  }
  return Fold(path);
}

// Avoid publishing paths or overflowing the kernel-object name limit.
std::wstring Digest(std::wstring value) {
  if (value.empty()) return {};
  UCHAR hash[32]{};
  if (!BCRYPT_SUCCESS(BCryptHash(
          BCRYPT_SHA256_ALG_HANDLE, nullptr, 0,
          reinterpret_cast<PUCHAR>(value.data()),
          static_cast<ULONG>(value.size() * sizeof(wchar_t)), hash,
          static_cast<ULONG>(sizeof(hash))))) {
    return {};
  }
  constexpr wchar_t digits[] = L"0123456789abcdef";
  std::wstring result;
  for (const auto b : hash) {
    result += digits[b >> 4];
    result += digits[b & 15];
  }
  return result;
}

std::wstring ObjectName(HANDLE item) {
  wchar_t name[256]{};
  DWORD used = 0;
  if (!item || !GetUserObjectInformationW(item, UOI_NAME, name, sizeof(name),
                                           &used)) {
    return {};
  }
  return name;
}

// File identifiers distinguish deployments, even when a package is replaced
// in place. Metadata only. If we cannot establish a release identity (e.g.
// debug JIT without app.so), keep the lease but skip the optional notification.
std::wstring ImageId(const std::wstring& path) {
  HANDLE file = CreateFileW(path.c_str(), FILE_READ_ATTRIBUTES, kSharing,
                            nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL,
                            nullptr);
  if (file == INVALID_HANDLE_VALUE) return {};
  BY_HANDLE_FILE_INFORMATION info{};
  const BOOL ok = GetFileInformationByHandle(file, &info);
  CloseHandle(file);
  if (!ok || (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
    return {};
  }
  std::wstring id;
  for (const auto field :
       {info.dwVolumeSerialNumber, info.nFileIndexHigh, info.nFileIndexLow,
        info.nFileSizeHigh, info.nFileSizeLow,
        info.ftLastWriteTime.dwHighDateTime, info.ftLastWriteTime.dwLowDateTime}) {
    id += L":" + std::to_wstring(field);
  }
  return id;
}

std::wstring ActivationName(const std::wstring& profile) {
  std::wstring path(kCapacity, L'\0');
  const auto n = GetModuleFileNameW(nullptr, path.data(), kCapacity);
  if (!n || n >= kCapacity) return {};
  path.resize(n);
  const auto slash = path.rfind(L'\\');
  if (slash == std::wstring::npos) return {};
  const auto directory = path.substr(0, slash + 1);
  const auto exe = ImageId(path);
  const auto aot = ImageId(directory + L"data\\app.so");
  const auto desktop = ObjectName(GetThreadDesktop(GetCurrentThreadId()));
  const auto station = ObjectName(GetProcessWindowStation());
  const auto name = Fold(path);
  if (exe.empty() || aot.empty() || desktop.empty() || station.empty() ||
      name.empty()) {
    return {};
  }
  const auto digest = Digest(profile + L"|" + name + L"|" + exe + L"|" + aot +
                             L"|" + station + L"|" + desktop);
  return digest.empty() ? std::wstring{} : kScope + digest + L".restore";
}

}  // namespace

Instance::~Instance() {
  if (activation_) CloseHandle(activation_);
  if (owns_) ReleaseMutex(mutex_);
  if (mutex_) CloseHandle(mutex_);
}

Instance::State Instance::Acquire() {
  if (mutex_) return State::kError;
  const auto profile = Digest(Profile());
  if (profile.empty()) return State::kError;
  const auto name = kScope + profile + L".lease";
  mutex_ = CreateMutexW(nullptr, FALSE, name.c_str());
  if (!mutex_) return State::kError;
  const DWORD result = WaitForSingleObject(mutex_, 0);
  if (result == WAIT_OBJECT_0 || result == WAIT_ABANDONED) {
    owns_ = true;
    const auto signal = ActivationName(profile);
    if (!signal.empty()) {
      SetLastError(ERROR_SUCCESS);
      activation_ = CreateEventW(nullptr, FALSE, FALSE, signal.c_str());
      if (activation_ && GetLastError() == ERROR_ALREADY_EXISTS) {
        CloseHandle(activation_);
        activation_ = nullptr;
      }
    }
    return State::kPrimary;
  }
  if (result != WAIT_TIMEOUT) return State::kError;

  // The lease is shared by all upgraded deployments. The event is narrower:
  // no searching for windows, external HWND messages, PIDs or focus grants.
  const auto signal = ActivationName(profile);
  if (signal.empty()) return State::kBusy;
  HANDLE event = OpenEventW(EVENT_MODIFY_STATE, FALSE, signal.c_str());
  if (!event) return State::kBusy;
  const BOOL notified = SetEvent(event);
  CloseHandle(event);
  return notified ? State::kNotified : State::kBusy;
}

bool Instance::Run(HWND window, const std::function<void()>& on_activate) {
  if (!owns_) return false;
  for (;;) {
    const DWORD result = MsgWaitForMultipleObjectsEx(
        activation_ ? 1 : 0, activation_ ? &activation_ : nullptr, INFINITE,
        QS_ALLINPUT, MWMO_INPUTAVAILABLE);
    if (result == WAIT_FAILED) return false;
    // Bound the message batch so continual pointer input cannot starve a
    // restore. MWMO_INPUTAVAILABLE also handles messages already peeked.
    MSG msg{};
    for (int i = 0; i < 64 && PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE);
         ++i) {
      if (msg.message == WM_QUIT) return true;
      TranslateMessage(&msg);
      DispatchMessageW(&msg);
    }
    if (activation_ && result == WAIT_OBJECT_0) {
      DWORD owner = 0;
      if (window && GetWindowThreadProcessId(window, &owner) ==
                        GetCurrentThreadId() &&
          owner == GetCurrentProcessId() && on_activate) {
        on_activate();
      }
    }
  }
}

}  // namespace chrono_profile
