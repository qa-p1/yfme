#ifndef RUNNER_SMALL_WINDOWS_H_
#define RUNNER_SMALL_WINDOWS_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <vector>

#include "win32_window.h"

// The picker, the popup and the page for screenshots: more views of yfme's one
// engine. An engine for each, as on the other systems, ends the app in Flutter
// 3.50: all engines of a program draw through one graphics state, and one that
// begins to draw takes it away from another that draws
// (github.com/flutter/flutter/issues/197347).
//
// The channel `yfme/small`: `make` makes a hidden window and gives the number
// of the view in it, and its handle. `lib/app/windows.dart` looks after the rest.
class SmallWindows {
 public:
  SmallWindows(flutter::BinaryMessenger* messenger,
               flutter::FlutterViewController* main);
  ~SmallWindows();

  SmallWindows(const SmallWindows&) = delete;
  SmallWindows& operator=(const SmallWindows&) = delete;

 private:
  class Window;

  FlutterDesktopEngineRef engine_;
  std::vector<std::unique_ptr<Window>> windows_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_SMALL_WINDOWS_H_
