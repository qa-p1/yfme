#include "small_windows.h"

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cstdint>
#include <utility>

// Exported by flutter_windows.dll and used by Flutter's own windows, but not in
// its public header (shell/platform/windows/flutter_windows_internal.h). The
// version of Flutter is fixed in the workflows, so it cannot change unseen.
extern "C" {
typedef struct {
  int width;
  int height;
} FlutterDesktopViewControllerProperties;

__declspec(dllimport) FlutterDesktopViewControllerRef
FlutterDesktopEngineCreateViewController(
    FlutterDesktopEngineRef engine,
    const FlutterDesktopViewControllerProperties* properties);
}

namespace {

// The wrapper keeps its handle to itself. An explicit instantiation may name a
// private member, which is the one way to it that the language allows.
FlutterDesktopViewControllerRef HandleOf(
    const flutter::FlutterViewController& controller);

template <auto Member>
struct Opened {
  friend FlutterDesktopViewControllerRef HandleOf(
      const flutter::FlutterViewController& controller) {
    return controller.*Member;
  }
};
template struct Opened<&flutter::FlutterViewController::controller_>;

}  // namespace

class SmallWindows::Window : public Win32Window {
 public:
  explicit Window(FlutterDesktopEngineRef engine) : engine_(engine) {}
  ~Window() override { Destroy(); }

  int64_t view() const {
    return controller_ ? FlutterDesktopViewControllerGetViewId(controller_)
                       : -1;
  }

 protected:
  bool OnCreate() override {
    if (!Win32Window::OnCreate()) {
      return false;
    }
    const RECT frame = GetClientArea();
    FlutterDesktopViewControllerProperties size = {};
    size.width = std::max<int>(1, frame.right - frame.left);
    size.height = std::max<int>(1, frame.bottom - frame.top);
    controller_ = FlutterDesktopEngineCreateViewController(engine_, &size);
    if (!controller_) {
      return false;
    }
    SetChildContent(FlutterDesktopViewGetHWND(
        FlutterDesktopViewControllerGetView(controller_)));
    return true;
  }

  void OnDestroy() override {
    if (controller_) {
      FlutterDesktopViewControllerDestroy(controller_);
      controller_ = nullptr;
    }
    Win32Window::OnDestroy();
  }

  LRESULT MessageHandler(HWND hwnd, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override {
    if (controller_) {
      LRESULT result = 0;
      if (FlutterDesktopViewControllerHandleTopLevelWindowProc(
              controller_, hwnd, message, wparam, lparam, &result)) {
        return result;
      }
    }
    return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
  }

 private:
  FlutterDesktopEngineRef engine_;
  FlutterDesktopViewControllerRef controller_ = nullptr;
};

SmallWindows::SmallWindows(flutter::BinaryMessenger* messenger,
                           flutter::FlutterViewController* main)
    : engine_(FlutterDesktopViewControllerGetEngine(HandleOf(*main))),
      channel_(std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "yfme/small",
          &flutter::StandardMethodCodec::GetInstance())) {
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "make") {
          result->NotImplemented();
          return;
        }
        auto window = std::make_unique<Window>(engine_);
        // Its place and size are given to it before it is shown.
        if (!window->Create(L"yfme", Win32Window::Point(10, 10),
                            Win32Window::Size(400, 400))) {
          result->Error("not_supported");
          return;
        }
        flutter::EncodableList made;
        made.push_back(flutter::EncodableValue(window->view()));
        made.push_back(flutter::EncodableValue(
            static_cast<int64_t>(reinterpret_cast<intptr_t>(window->GetHandle()))));
        windows_.push_back(std::move(window));
        result->Success(flutter::EncodableValue(made));
      });
}

SmallWindows::~SmallWindows() {
  channel_->SetMethodCallHandler(nullptr);
}
