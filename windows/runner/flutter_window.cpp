#include "flutter_window.h"

#include <optional>
#include <variant>

#include "flutter/generated_plugin_registrant.h"
#include "window_glass.h"
#include "world_time.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::NotifyProfileActivation() {
  if (!flutter_controller_ || !flutter_controller_->engine()) return;
  // Dart owns the tray/offstage state. Do not force-show the HWND here.
  flutter::MethodChannel<flutter::EncodableValue> channel(
      flutter_controller_->engine()->messenger(),
      "clock_calendar_app/instance", &flutter::StandardMethodCodec::GetInstance());
  channel.InvokeMethod("restore", nullptr);
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  chrono_world_time::Register(flutter_controller_->engine()->messenger());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  window_glass_channel_ = std::make_unique<WindowGlassChannel>(
      flutter_controller_->engine()->messenger(),
      "clock_calendar_app/window_glass",
      &flutter::StandardMethodCodec::GetInstance());
  window_glass_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto* arguments = call.arguments();
        if (call.method_name() == "setMiniMode") {
          const auto* enabled =
              arguments == nullptr ? nullptr : std::get_if<bool>(arguments);
          if (enabled == nullptr) {
            result->Error("invalid_arguments", "Expected a boolean mini mode.");
            return;
          }
          result->Success(flutter::EncodableValue(SetMiniMode(*enabled)));
          return;
        }
        if (call.method_name() != "apply") {
          result->NotImplemented();
          return;
        }

        const auto* argument_map =
            arguments == nullptr
                ? nullptr
                : std::get_if<flutter::EncodableMap>(arguments);
        if (argument_map == nullptr) {
          result->Error("invalid_arguments",
                        "Expected a map containing a boolean enabled value.");
          return;
        }

        const auto enabled_entry = argument_map->find(
            flutter::EncodableValue(std::string("enabled")));
        if (enabled_entry == argument_map->end()) {
          result->Error("invalid_arguments",
                        "Expected a boolean enabled value.");
          return;
        }

        const auto* enabled = std::get_if<bool>(&enabled_entry->second);
        if (enabled == nullptr) {
          result->Error("invalid_arguments",
                        "Expected a boolean enabled value.");
          return;
        }

        const auto legacy_acrylic_entry = argument_map->find(
            flutter::EncodableValue(std::string("legacyAccentAcrylic")));
        const auto* legacy_acrylic =
            legacy_acrylic_entry == argument_map->end()
                ? nullptr
                : std::get_if<bool>(&legacy_acrylic_entry->second);
        if (legacy_acrylic_entry != argument_map->end() &&
            legacy_acrylic == nullptr) {
          result->Error("invalid_arguments",
                        "legacyAccentAcrylic must be a boolean value.");
          return;
        }

        window_glass_has_request_ = true;
        window_glass_requested_ = *enabled;
        window_glass_legacy_acrylic_ = legacy_acrylic != nullptr &&
                                       *legacy_acrylic;
        ReapplyWindowGlass();
        result->Success(
            flutter::EncodableValue(window_glass_configured_));
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (window_glass_channel_) {
    window_glass_channel_->SetMethodCallHandler(nullptr);
    window_glass_channel_.reset();
  }

  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_DWMCOMPOSITIONCHANGED ||
      message == WM_DWMCOLORIZATIONCOLORCHANGED) {
    ReapplyWindowGlass();
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

void FlutterWindow::ReapplyWindowGlass() {
  if (!window_glass_has_request_) {
    return;
  }

  const bool accepted = ApplyWindowGlass(GetHandle(), window_glass_requested_,
                                         window_glass_legacy_acrylic_);
  // Extending the DWM frame can change the non-client area at the same size.
  UpdateMiniWindowRegion();
  const bool configured = window_glass_requested_ && accepted;
  if (!window_glass_state_known_ || window_glass_configured_ != configured) {
    ReportWindowGlassState(configured);
  }
}

void FlutterWindow::ReportWindowGlassState(bool configured) {
  window_glass_state_known_ = true;
  window_glass_configured_ = configured;
  if (window_glass_channel_) {
    window_glass_channel_->InvokeMethod(
        "changed", std::make_unique<flutter::EncodableValue>(configured));
  }
}
