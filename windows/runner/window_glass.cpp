#include "window_glass.h"

#include <dwmapi.h>

namespace {

constexpr DWORD kMinimumSystemBackdropBuild = 22523;
constexpr DWORD kMinimumAlphaBackdropBuild = 26100;
// SDK 10.0.22621 lacks this enumerator. Microsoft's current dwmapi.h defines
// DWMWA_REDIRECTIONBITMAP_ALPHA immediately after SYSTEMBACKDROP_TYPE (38):
// https://github.com/microsoft/win32metadata/blob/main/generation/WinSDK/RecompiledIdlHeaders/um/dwmapi.h
constexpr auto kRedirectionBitmapAlphaAttribute =
    static_cast<DWMWINDOWATTRIBUTE>(39);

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
  const DWORD build = WindowsBuildNumber();
  return build >= kMinimumSystemBackdropBuild;
}

bool SupportsRedirectionAlpha() noexcept {
  const DWORD build = WindowsBuildNumber();
  return build >= kMinimumAlphaBackdropBuild;
}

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

bool ResetWindowGlass(HWND window, bool supports_alpha) noexcept {
  const bool accent_result = ClearAccentPolicy(window);
  const DWM_SYSTEMBACKDROP_TYPE backdrop = DWMSBT_NONE;
  const HRESULT backdrop_result = DwmSetWindowAttribute(
      window, DWMWA_SYSTEMBACKDROP_TYPE, &backdrop, sizeof(backdrop));
  const MARGINS margins{0, 0, 0, 0};
  const HRESULT frame_result = DwmExtendFrameIntoClientArea(window, &margins);

  HRESULT alpha_result = S_OK;
  if (supports_alpha) {
    const BOOL use_alpha = FALSE;
    alpha_result = DwmSetWindowAttribute(
        window, kRedirectionBitmapAlphaAttribute, &use_alpha, sizeof(use_alpha));
  }
  return accent_result && SUCCEEDED(backdrop_result) && SUCCEEDED(frame_result) &&
         SUCCEEDED(alpha_result);
}

}  // namespace

bool ApplyWindowGlass(HWND window, bool enabled,
                      bool legacy_accent_acrylic) noexcept {
  if (window == nullptr || !IsWindow(window)) {
    return false;
  }

  const bool supports_alpha = SupportsRedirectionAlpha();
  if (!enabled) {
    return ResetWindowGlass(window, supports_alpha);
  }

  if (legacy_accent_acrylic) {
    BOOL composition_enabled = FALSE;
    const HRESULT composition_result =
        DwmIsCompositionEnabled(&composition_enabled);
    if (FAILED(composition_result) || !composition_enabled) {
      ResetWindowGlass(window, supports_alpha);
      return false;
    }

    const MARGINS frame_margins{-1, -1, -1, -1};
    const HRESULT frame_result =
        DwmExtendFrameIntoClientArea(window, &frame_margins);
    // ACCENT_ENABLE_ACRYLICBLURBEHIND takes its tint as AABBGGRR.
    const bool accent_result =
        SetAccentPolicy(window, ACCENT_ENABLE_ACRYLICBLURBEHIND, 2,
                        0xCCFAF6F0);
    if (FAILED(frame_result) || !accent_result) {
      ResetWindowGlass(window, supports_alpha);
      return false;
    }
    return true;
  }

  if (!SupportsSystemBackdrop()) {
    return false;
  }

  // window_manager may have left ACCENT_ENABLE_TRANSPARENTGRADIENT on the
  // top-level HWND. Clear it before asking DWM for a system backdrop so the
  // two composition paths do not compete for the same surface.
  if (!ClearAccentPolicy(window)) {
    ResetWindowGlass(window, supports_alpha);
    return false;
  }

  BOOL composition_enabled = FALSE;
  const HRESULT composition_result = DwmIsCompositionEnabled(&composition_enabled);
  if (FAILED(composition_result) || !composition_enabled) {
    ResetWindowGlass(window, supports_alpha);
    return false;
  }

  // The Flutter surface must supply premultiplied alpha. API success alone
  // cannot confirm that the child surface actually exposes the DWM material.
  if (supports_alpha) {
    const BOOL use_alpha = TRUE;
    const HRESULT alpha_result = DwmSetWindowAttribute(
        window, kRedirectionBitmapAlphaAttribute, &use_alpha,
        sizeof(use_alpha));
    if (FAILED(alpha_result)) {
      ResetWindowGlass(window, supports_alpha);
      return false;
    }
  }

  const MARGINS frame_margins{-1, -1, -1, -1};
  const HRESULT frame_result =
      DwmExtendFrameIntoClientArea(window, &frame_margins);
  if (FAILED(frame_result)) {
    ResetWindowGlass(window, supports_alpha);
    return false;
  }

  const DWM_SYSTEMBACKDROP_TYPE backdrop = DWMSBT_TRANSIENTWINDOW;
  const HRESULT result = DwmSetWindowAttribute(
      window, DWMWA_SYSTEMBACKDROP_TYPE, &backdrop, sizeof(backdrop));
  if (FAILED(result)) {
    ResetWindowGlass(window, supports_alpha);
  }
  return SUCCEEDED(result);
}
