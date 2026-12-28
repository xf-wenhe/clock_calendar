#include "window_glass.h"

#include <dwmapi.h>

namespace {

constexpr DWORD kMinimumAlphaBackdropBuild = 26100;
// SDK 10.0.22621 lacks this enumerator. Microsoft's current dwmapi.h defines
// DWMWA_REDIRECTIONBITMAP_ALPHA immediately after SYSTEMBACKDROP_TYPE (38):
// https://github.com/microsoft/win32metadata/blob/main/generation/WinSDK/RecompiledIdlHeaders/um/dwmapi.h
constexpr auto kRedirectionBitmapAlphaAttribute =
    static_cast<DWMWINDOWATTRIBUTE>(39);

bool SupportsAlphaBackdrop() noexcept {
  using RtlGetVersionFunction = LONG(WINAPI*)(OSVERSIONINFOW*);
  const HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
  if (ntdll == nullptr) {
    return false;
  }

  const auto rtl_get_version = reinterpret_cast<RtlGetVersionFunction>(
      GetProcAddress(ntdll, "RtlGetVersion"));
  if (rtl_get_version == nullptr) {
    return false;
  }

  OSVERSIONINFOW version{};
  version.dwOSVersionInfoSize = sizeof(version);
  if (rtl_get_version(&version) != 0) {
    return false;
  }

  return version.dwMajorVersion > 10 ||
         (version.dwMajorVersion == 10 &&
          version.dwBuildNumber >= kMinimumAlphaBackdropBuild);
}

bool ResetWindowGlass(HWND window, bool supports_alpha) noexcept {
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
  return SUCCEEDED(backdrop_result) && SUCCEEDED(frame_result) &&
         SUCCEEDED(alpha_result);
}

}  // namespace

bool ApplyWindowGlass(HWND window, bool enabled) noexcept {
  if (window == nullptr || !IsWindow(window)) {
    return false;
  }

  const bool supports_alpha = SupportsAlphaBackdrop();
  if (!enabled) {
    return ResetWindowGlass(window, supports_alpha);
  }

  if (!supports_alpha) {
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
  const BOOL use_alpha = TRUE;
  const HRESULT alpha_result = DwmSetWindowAttribute(
      window, kRedirectionBitmapAlphaAttribute, &use_alpha, sizeof(use_alpha));
  if (FAILED(alpha_result)) {
    ResetWindowGlass(window, supports_alpha);
    return false;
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
