#ifndef RUNNER_PROFILE_INSTANCE_H_
#define RUNNER_PROFILE_INSTANCE_H_

#include <windows.h>

#include <functional>

namespace chrono_profile {

// Cooperative, single-session lease for the desktop application's data folder.
// Acquire on the UI thread before initializing Flutter. Keep it alive until
// the engine and its stores are destroyed, including on early return.
class Instance final {
 public:
  enum class State { kPrimary, kNotified, kBusy, kError };

  Instance() = default;
  ~Instance();
  Instance(const Instance&) = delete;
  Instance& operator=(const Instance&) = delete;

  State Acquire();
  bool Run(HWND window, const std::function<void()>& on_activate);

 private:
  HANDLE mutex_ = nullptr;
  HANDLE activation_ = nullptr;
  bool owns_ = false;
};

}  // namespace chrono_profile

#endif  // RUNNER_PROFILE_INSTANCE_H_
