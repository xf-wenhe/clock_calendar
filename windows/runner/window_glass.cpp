#include "window_glass.h"

#include <dwmapi.h>

namespace {

constexpr DWORD kMinimumSystemBackdropBuild = 22523;
// DWMWA_USE_IMMERSIVE_DARK_MODE and DWMWA_CAPTION_COLOR are missing from the
// pinned 10.0.22621 SDK headers but are supported by Windows 11.
constexpr auto kUseImmersiveDarkMode =
    static_cast<DWMWINDOWATTRIBUTE>(20);
constexpr auto kCaptionColor = static_cast<DWMWINDOWATTRIBUTE>(35);
constexpr COLORREF kNoCaptionColor = 0xFFFFFFFE;

enum ACCENT_STATE : int {
  ACCENT_DISABLED = 0,
  ACCENT_ENABLE_ACRYLICBLURBEHIND = 4,
};

struct ACCENT_POLICY {
  DWORD accent_state;
  DWORD accent_flags;
  DWORD gradient_color;
  DWORD animation_id;
};

enum WINDOWCOMPOSITIONATTRIB : int {
  WCA_ACCENT_POLICY = 19,
};

struct WINDOWCOMPOSITIONATTRIBUTEDATA {
  WINDOWCOMPOSITIONATTRIB attribute;
  PVOID data;
  SIZE_T size;
};

using SetWindowCompositionAttributeFunction = BOOL(WINAPI *)(
    HWND, WINDOWCOMPOSITIONATTRIBUTEDATA *);

DWORD WindowsBuildNumber() noexcept {
  using RtlGetVersionFunction = LONG(WINAPI*)(OSVERSIONINFOW*);
  const HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
  if (ntdll == nullptr) {
    return 0;
  }
  const auto rtl_get_version = reinterpret_cast<RtlGetVersionFunction>(
      GetProcAddress(ntdll, "RtlGetVersion"));
  if (rtl_get_version == nullptr) {
    return 0;
  }
  OSVERSIONINFOW version{};
  version.dwOSVersionInfoSize = sizeof(version);
  if (rtl_get_version(&version) != 0) {
    return 0;
  }
  return version.dwBuildNumber;
}

bool SupportsSystemBackdrop() noexcept {
  return WindowsBuildNumber() >= kMinimumSystemBackdropBuild;
}

bool SetAccentPolicy(HWND window, ACCENT_STATE state, DWORD flags,
                     DWORD gradient_color) noexcept {
  const HMODULE user32 = GetModuleHandleW(L"user32.dll");
  if (user32 == nullptr) {
    return false;
  }
  const auto set_window_composition_attribute =
      reinterpret_cast<SetWindowCompositionAttributeFunction>(
          GetProcAddress(user32, "SetWindowCompositionAttribute"));
  if (set_window_composition_attribute == nullptr) {
    return false;
  }
  ACCENT_POLICY policy{static_cast<DWORD>(state), flags, gradient_color, 0};
  WINDOWCOMPOSITIONATTRIBUTEDATA data{
      WCA_ACCENT_POLICY, &policy, sizeof(policy)};
  return set_window_composition_attribute(window, &data) == TRUE;
}

bool ClearAccentPolicy(HWND window) noexcept {
  return SetAccentPolicy(window, ACCENT_DISABLED, 0, 0);
}

bool ResetWindowGlass(HWND window) noexcept {
  ClearAccentPolicy(window);
  const DWM_SYSTEMBACKDROP_TYPE backdrop = DWMSBT_NONE;
  const HRESULT backdrop_result = DwmSetWindowAttribute(
      window, DWMWA_SYSTEMBACKDROP_TYPE, &backdrop, sizeof(backdrop));
  const MARGINS margins{0, 0, 0, 0};
  const HRESULT frame_result = DwmExtendFrameIntoClientArea(window, &margins);
  return SUCCEEDED(backdrop_result) && SUCCEEDED(frame_result);
}

}  // namespace

bool ApplyWindowGlass(HWND window, bool enabled,
                      bool legacy_accent_acrylic) noexcept {
  if (window == nullptr || !IsWindow(window)) {
    return false;
  }
  if (!enabled) {
    return ResetWindowGlass(window);
  }

  if (legacy_accent_acrylic) {
    BOOL composition_enabled = FALSE;
    const HRESULT composition_result =
        DwmIsCompositionEnabled(&composition_enabled);
    if (FAILED(composition_result) || !composition_enabled) {
      ResetWindowGlass(window);
      return false;
    }
    const MARGINS margins{-1, -1, -1, -1};
    const HRESULT frame_result = DwmExtendFrameIntoClientArea(window, &margins);
    // ACCENT_ENABLE_ACRYLICBLURBEHIND takes its tint as AABBGGRR.
    const bool accent_result =
        SetAccentPolicy(window, ACCENT_ENABLE_ACRYLICBLURBEHIND, 2,
                        0xCCFAF6F0);
    if (FAILED(frame_result) || !accent_result) {
      ResetWindowGlass(window);
      return false;
    }
    return true;
  }

  if (!SupportsSystemBackdrop()) {
    return false;
  }
  // Match the upstream Windows 11 backdrop setup. Caption attributes are
  // optional; their failure must not suppress an otherwise accepted backdrop.
  // The Flutter view also needs alpha output, so apply the backdrop before
  // the first Flutter frame and keep the redirection alpha at its default.
  ClearAccentPolicy(window);
  BOOL composition_enabled = FALSE;
  const HRESULT composition_result = DwmIsCompositionEnabled(&composition_enabled);
  if (FAILED(composition_result) || !composition_enabled) {
    ResetWindowGlass(window);
    return false;
  }
  const MARGINS margins{-1, -1, -1, -1};
  const HRESULT frame_result = DwmExtendFrameIntoClientArea(window, &margins);
  if (FAILED(frame_result)) {
    ResetWindowGlass(window);
    return false;
  }
  const BOOL dark_mode = FALSE;
  DwmSetWindowAttribute(window, kUseImmersiveDarkMode, &dark_mode,
                        sizeof(dark_mode));
  DwmSetWindowAttribute(window, kCaptionColor, &kNoCaptionColor,
                        sizeof(kNoCaptionColor));
  const DWM_SYSTEMBACKDROP_TYPE backdrop = DWMSBT_TRANSIENTWINDOW;
  const HRESULT result = DwmSetWindowAttribute(
      window, DWMWA_SYSTEMBACKDROP_TYPE, &backdrop, sizeof(backdrop));
  if (FAILED(result)) {
    ResetWindowGlass(window);
  }
  return SUCCEEDED(result);
}
