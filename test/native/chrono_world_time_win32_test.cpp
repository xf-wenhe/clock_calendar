// Native Windows test. Not part of "flutter test". Invoke the PowerShell
// harness beside this file from a Visual Studio x64 developer shell.
#include "world_time.h"

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>

#include <cstdio>
#include <iterator>
#include <limits>
#include <memory>
#include <variant>

namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;
int checks = 0;
int failures = 0;

void Check(bool passed, const char* label) {
  ++checks;
  if (passed) return;
  ++failures;
  std::fprintf(stderr, "FAILED: %s\n", label);
}

class Host final : public flutter::BinaryMessenger {
 public:
  void Send(const std::string&, const uint8_t*, size_t,
            flutter::BinaryReply) const override {}
  void SetMessageHandler(const std::string& channel,
                         flutter::BinaryMessageHandler handler) override {
    Check(channel == "clock_calendar_app/world_time", "channel registration");
    receiver = std::move(handler);
  }

  struct Response {
    std::string status;
    EncodableMap data;
  };

  Response Call(EncodableValue arg, const std::string& method = "offsets") {
    const auto& codec = flutter::StandardMethodCodec::GetInstance();
    auto bytes = codec.EncodeMethodCall(flutter::MethodCall<EncodableValue>(
        method, std::make_unique<EncodableValue>(std::move(arg))));
    Response reply;
    auto response = flutter::MethodResultFunctions<EncodableValue>(
        [&](const EncodableValue* result) {
          reply.status = "ok";
          if (result && std::get_if<EncodableMap>(result)) {
            reply.data = std::get<EncodableMap>(*result);
          }
        },
        [&](const std::string& code, const std::string&, const EncodableValue*) {
          reply.status = code;
        },
        [&]() { reply.status = "missing"; });
    int answers = 0;
    receiver(bytes->data(), bytes->size(), [&](const uint8_t* msg, size_t n) {
      ++answers;
      if (n == 0) {
        response.NotImplemented();
      } else {
        Check(codec.DecodeAndProcessResponseEnvelope(msg, n, &response),
              "Flutter method response envelope");
      }
    });
    Check(answers == 1, "single response");
    return reply;
  }

  flutter::BinaryMessageHandler receiver;
};

}  // namespace

int main() {
  using chrono_world_time::GetOffsets;
  using chrono_world_time::kWindowsZones;
  using chrono_world_time::ReadZones;
  const auto zones = ReadZones();
  Check(zones.size() == std::size(kWindowsZones), "complete curated catalog");
  const auto missing = GetOffsets(0, {});
  Check(missing && missing->empty(), "missing zones do not invent UTC");
  Check(!GetOffsets(-1, zones), "pre-1970 rejected");
  Check(!GetOffsets(4133980800000LL, zones), "2101 rejected");
  Check(!GetOffsets(std::numeric_limits<int64_t>::max(), zones),
        "tick overflow rejected");
  Check(GetOffsets(4133980799999LL, zones).has_value(), "end of 2100 included");

  struct Sample {
    const char* zone;
    int64_t millis;
    int expected;
  };
  constexpr Sample samples[] = {
      // UTC 2026-03-08 06:59 -> 07:00 and 11-01 05:59 -> 06:00.
      {"Eastern Standard Time", 1772953140000LL, -300},
      {"Eastern Standard Time", 1772953200000LL, -240},
      {"Eastern Standard Time", 1793512740000LL, -240},
      {"Eastern Standard Time", 1793512800000LL, -300},
      // US daylight saving started in April in 2006, in March from 2007.
      {"Eastern Standard Time", 1142769900000LL, -300},
      {"Eastern Standard Time", 1174305900000LL, -240},
      // UTC 2026-03-29 / 10-25 00:59 -> 01:00.
      {"GMT Standard Time", 1774745940000LL, 0},
      {"GMT Standard Time", 1774746000000LL, 60},
      {"GMT Standard Time", 1792889940000LL, 60},
      {"GMT Standard Time", 1792890000000LL, 0},
      {"Romance Standard Time", 1774745940000LL, 60},
      {"Romance Standard Time", 1774746000000LL, 120},
      // UTC 2026-04-04 / 10-03 15:59 -> 16:00, Sydney.
      {"AUS Eastern Standard Time", 1775318340000LL, 660},
      {"AUS Eastern Standard Time", 1775318400000LL, 600},
      {"AUS Eastern Standard Time", 1791043140000LL, 600},
      {"AUS Eastern Standard Time", 1791043200000LL, 660},
      // December 31 UTC, including the local year boundary and fractions.
      {"India Standard Time", 1798749900000LL, 330},
      {"Nepal Standard Time", 1798749900000LL, 345},
      {"China Standard Time", 1798749900000LL, 480},
      {"New Zealand Standard Time", 1798749900000LL, 780},
      {"Pacific Standard Time", 1768439700000LL, -480},
      {"Pacific Standard Time", 1784078100000LL, -420},
  };

  Host host;
  chrono_world_time::Register(&host);
  Check(static_cast<bool>(host.receiver), "persists after registration");
  if (!host.receiver) return 2;
  for (const auto& sample : samples) {
    const auto reply = host.Call(EncodableValue(sample.millis));
    const auto row = reply.data.find(EncodableValue(std::string(sample.zone)));
    Check(reply.status == "ok" && reply.data.size() == zones.size(),
          "wire result matches curated count");
    const auto* value = row == reply.data.end()
                            ? nullptr
                            : std::get_if<int32_t>(&row->second);
    Check(value && *value == sample.expected, sample.zone);
    if (!value || *value != sample.expected) {
      std::fprintf(stderr, "  at %lld expected %d got %d\n", sample.millis,
                   sample.expected, value ? *value : -9999);
    }
  }
  Check(host.Call(EncodableValue(0)).status == "ok", "32-bit Unix epoch");
  for (const auto& invalid :
       {EncodableValue(-1), EncodableValue(4133980800000LL),
        EncodableValue(false), EncodableValue(std::string("unknown zone")),
        EncodableValue(), EncodableValue(2.5), EncodableValue(EncodableMap{})}) {
    Check(host.Call(invalid).status == "invalid_instant",
          "invalid method argument refused");
  }
  Check(host.Call(EncodableValue(0), "unknown").status == "missing",
        "unrecognized method");
  std::printf("WORLD_TIME_WINDOWS checks=%d failures=%d zones=%zu cases=%zu\n",
              checks, failures, zones.size(), std::size(samples));
  return failures == 0 ? 0 : 1;
}
