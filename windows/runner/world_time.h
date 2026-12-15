#ifndef RUNNER_WORLD_TIME_H_
#define RUNNER_WORLD_TIME_H_

#include <windows.h>

#include <cstdint>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace flutter {
class BinaryMessenger;
}

namespace chrono_world_time {

void Register(flutter::BinaryMessenger* messenger);

// The Windows time zone key is not a localized display name. These identifiers
// are also the wire keys understood by lib/world_time/world_time_model.dart.
inline constexpr const wchar_t* kWindowsZones[] = {
    L"China Standard Time",       L"Tokyo Standard Time",
    L"Singapore Standard Time",   L"India Standard Time",
    L"Nepal Standard Time",       L"Arabian Standard Time",
    L"GMT Standard Time",         L"Romance Standard Time",
    L"Eastern Standard Time",     L"Pacific Standard Time",
    L"E. South America Standard Time",
    L"AUS Eastern Standard Time", L"New Zealand Standard Time",
    L"Central Standard Time",     L"W. Europe Standard Time",
    L"South Africa Standard Time",
};

inline constexpr int64_t kTicksPerMs = 10000;
inline constexpr int64_t kUnixEpoch = 116444736000000000LL;
using Offsets = std::map<std::string, int32_t>;
using Zones = std::vector<std::pair<std::string, DYNAMIC_TIME_ZONE_INFORMATION>>;

inline Zones ReadZones() {
  Zones zones;
  for (DWORD i = 0; i < 1024; ++i) {
    DYNAMIC_TIME_ZONE_INFORMATION zone{};
    // Includes all standard Windows zones, not just the machine's own zone.
    const DWORD code = EnumDynamicTimeZoneInformation(i, &zone);
    if (code == ERROR_NO_MORE_ITEMS) break;
    if (code != ERROR_SUCCESS) break;
    for (const auto* key : kWindowsZones) {
      if (std::wstring_view(zone.TimeZoneKeyName) != key) continue;
      std::string wire_key;
      // The curated keys contain ASCII only. Never send localized registry
      // data to Dart, which could vary by the machine's UI language.
      for (const wchar_t* c = key; *c != L'\0'; ++c) {
        wire_key.push_back(static_cast<char>(*c));
      }
      zones.emplace_back(std::move(wire_key), zone);
      break;
    }
  }
  return zones;
}

// utc_ms is an instant, not an ambiguous local wall time. Compute the actual
// per-date bias by converting both sets of civil components on the same scale.
// Never use zone.Bias alone: it omits daylight saving, historical rules and
// fractional-hour differences. No clocks, time zones or settings are changed.
inline std::optional<Offsets> GetOffsets(int64_t utc_ms, const Zones& zones) {
  if (utc_ms < 0 || utc_ms >= 4133980800000LL) return std::nullopt;  // [1970, 2101)
  const int64_t utc_ticks = utc_ms * kTicksPerMs + kUnixEpoch;
  const FILETIME input{static_cast<DWORD>(utc_ticks & 0xffffffffLL),
                       static_cast<DWORD>(utc_ticks >> 32)};
  SYSTEMTIME utc{};
  if (!FileTimeToSystemTime(&input, &utc)) return std::nullopt;
  Offsets offsets;
  for (const auto& entry : zones) {
    SYSTEMTIME local{};
    FILETIME as_utc{};
    if (!SystemTimeToTzSpecificLocalTimeEx(&entry.second, &utc, &local) ||
        !SystemTimeToFileTime(&local, &as_utc)) {
      continue;  // Unsupported cities are presented as unavailable, not UTC.
    }
    const auto ticks =
        (static_cast<int64_t>(as_utc.dwHighDateTime) << 32) |
        static_cast<int64_t>(as_utc.dwLowDateTime);
    const auto difference = ticks - utc_ticks;
    constexpr int64_t per_minute = 60 * 1000 * kTicksPerMs;
    if (difference % per_minute != 0) continue;
    const auto minutes = difference / per_minute;
    if (minutes >= -12 * 60 && minutes <= 14 * 60) {
      offsets.emplace(entry.first, static_cast<int32_t>(minutes));
    }
  }
  return offsets;
}

}  // namespace chrono_world_time

#endif  // RUNNER_WORLD_TIME_H_
