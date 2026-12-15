# audioplayers_windows 3.1.0 (MIT, Copyright (c) 2017 Luan Nico).
# Keep the upstream license in third_party/audioplayers/LICENSE.
#
# Upstream stores a static unique_ptr to the global event handler AND creates
# another owner for Flutter. EventChannel::SetStreamHandler takes ownership in
# its messenger callback. At process exit the static deleter can consequently
# dereference a freed handler even if no Dart AudioPlayer was ever created.
# Transfer ownership once and retain only a plugin-local, non-owning pointer.
#
# This adaptation is pinned to one translation unit. It never edits the SDK,
# pub cache or generated plugin registry. When updating the dependency, audit
# ownership again and remove the workaround if upstream no longer needs it.
function(chrono_fix_audio_events)
  set(plugin audioplayers_windows_plugin)
  get_target_property(plugin_dir ${plugin} SOURCE_DIR)
  get_target_property(sources ${plugin} SOURCES)
  set(input "${plugin_dir}/audioplayers_windows_plugin.cpp")
  set(output "${CMAKE_CURRENT_BINARY_DIR}/chrono_audio/chrono_audio_plugin.cpp")
  set(original_sha "ef7b114c97fc1130f83dab88d6d0f881d24f1f1a0e243925a3612a41f4be6663")
  set(patched_sha "7439ae83c241f4af3d2453b5c7c77de93483a3981332f68aa7d58fb47a27ef53")
  # CMake file(WRITE) can use native CRLF on Windows. Check both the in-memory
  # source (LF) and the exact bytes produced for compilation.
  set(patched_crlf_sha "347ebd2951953e82af36b1a8540b71cf12d1a51f2a36c91992655e10a69e4a45")
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${input}")

  file(SHA256 "${input}" actual)
  if(NOT actual STREQUAL original_sha)
    message(FATAL_ERROR
      "CHRONO: unexpected audioplayers_windows source (${actual}). "
      "Review event ownership before changing the pinned patch.")
  endif()
  file(READ "${input}" code)
  string(REPLACE
    [=[  static inline std::unique_ptr<EventStreamHandler<>> globalEvents{};]=]
    [=[  // The EventChannel's messenger owns this handler for the registration.
  // Keep only a borrowed pointer, as CreatePlayer does for per-player events.
  EventStreamHandler<>* globalEvents = nullptr;]=]
    code "${code}")
  string(REPLACE
    [=[  globalEvents = std::make_unique<EventStreamHandler<>>();
  auto _obj_stm_handle =
      static_cast<StreamHandler<EncodableValue>*>(globalEvents.get());
  std::unique_ptr<StreamHandler<EncodableValue>> _ptr{_obj_stm_handle};
  _globalEventChannel->SetStreamHandler(std::move(_ptr));]=]
    [=[  auto events = std::make_unique<EventStreamHandler<>>();
  plugin->globalEvents = events.get();
  _globalEventChannel->SetStreamHandler(std::move(events));]=]
    code "${code}")
  string(SHA256 actual "${code}")
  if(NOT actual STREQUAL patched_sha)
    message(FATAL_ERROR "CHRONO: audio ownership patch did not match exactly.")
  endif()

  # Preserve every other source, including the media engine and audio player.
  set(matches 0)
  set(updated)
  foreach(item IN LISTS sources)
    get_filename_component(path "${item}" ABSOLUTE BASE_DIR "${plugin_dir}")
    if(path STREQUAL input)
      list(APPEND updated "${output}")
      math(EXPR matches "${matches} + 1")
    else()
      list(APPEND updated "${item}")
    endif()
  endforeach()
  if(NOT matches EQUAL 1)
    message(FATAL_ERROR "CHRONO: expected one Windows audio plugin source.")
  endif()
  if(IS_SYMLINK "${CMAKE_CURRENT_BINARY_DIR}/chrono_audio" OR IS_SYMLINK "${output}")
    message(FATAL_ERROR "CHRONO: unexpected link at audio patch output.")
  endif()
  set(existing "")
  if(EXISTS "${output}")
    file(SHA256 "${output}" existing)
  endif()
  if(NOT existing STREQUAL patched_sha AND NOT existing STREQUAL patched_crlf_sha)
    file(WRITE "${output}" "${code}")
    file(SHA256 "${output}" existing)
    if(NOT existing STREQUAL patched_sha AND NOT existing STREQUAL patched_crlf_sha)
      message(FATAL_ERROR "CHRONO: generated audio source checksum mismatch.")
    endif()
  endif()
  set_property(TARGET ${plugin} PROPERTY SOURCES "${updated}")
  target_include_directories(${plugin} PRIVATE "${plugin_dir}")
endfunction()

chrono_fix_audio_events()
