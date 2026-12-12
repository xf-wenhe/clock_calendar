#ifndef RUNNER_WINDOW_GLASS_H_
#define RUNNER_WINDOW_GLASS_H_

#include <windows.h>

// Requests the system-drawn transient-window backdrop from DWM.
// The return value reports the OS request only; visual rendering still depends
// on the Flutter surface and must be checked on the target machine.
bool ApplyWindowGlass(HWND window, bool enabled) noexcept;

#endif  // RUNNER_WINDOW_GLASS_H_
