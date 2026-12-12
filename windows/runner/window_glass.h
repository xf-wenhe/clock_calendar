#ifndef RUNNER_WINDOW_GLASS_H_
#define RUNNER_WINDOW_GLASS_H_

#include <windows.h>

// Requests a native Windows backdrop through DWM or the legacy Accent policy.
// The return value reports API acceptance only; rendered pixels still need a
// visual check on the target machine.
bool ApplyWindowGlass(HWND window, bool enabled,
                      bool legacy_accent_acrylic) noexcept;

#endif  // RUNNER_WINDOW_GLASS_H_
