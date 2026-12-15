#include "world_time.h"

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <variant>

namespace chrono_world_time {

void Register(flutter::BinaryMessenger* messenger) {
  using flutter::EncodableValue;
  // Flutter's messenger owns the handler. It captures no window/native pointer;
  // the cache goes out of scope with this engine and is populated on first use.
  flutter::MethodChannel<EncodableValue> channel(
      messenger, "clock_calendar_app/world_time",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler(
      [zones = Zones{}, loaded_at = ULONGLONG{0}](
          const flutter::MethodCall<EncodableValue>& call,
          std::unique_ptr<flutter::MethodResult<EncodableValue>> result) mutable {
        if (call.method_name() != "offsets") {
          result->NotImplemented();
          return;
        }
        const auto* value = call.arguments();
        if (!value ||
            (!std::get_if<int64_t>(value) && !std::get_if<int32_t>(value))) {
          result->Error("invalid_instant", "Expected Unix milliseconds.");
          return;
        }
        const auto now = GetTickCount64();
        if (zones.empty() || now - loaded_at >= 600000) {
          zones = ReadZones();
          loaded_at = now;
        }
        const auto offsets = GetOffsets(value->LongValue(), zones);
        if (!offsets) {
          result->Error("invalid_instant", "Expected a date in 1970-2100.");
          return;
        }
        flutter::EncodableMap values;
        for (const auto& entry : *offsets) {
          values.emplace(EncodableValue(entry.first),
                         EncodableValue(entry.second));
        }
        result->Success(EncodableValue(std::move(values)));
      });
}

}  // namespace chrono_world_time
