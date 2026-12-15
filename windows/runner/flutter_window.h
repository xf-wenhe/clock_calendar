#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();
  void NotifyProfileActivation();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  using WindowGlassChannel =
      flutter::MethodChannel<flutter::EncodableValue>;

  void ReapplyWindowGlass();
  void ReportWindowGlassState(bool configured);

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<WindowGlassChannel> window_glass_channel_;
  bool window_glass_has_request_ = false;
  bool window_glass_requested_ = false;
  bool window_glass_legacy_acrylic_ = false;
  bool window_glass_state_known_ = false;
  bool window_glass_configured_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
