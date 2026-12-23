#include "words_channel.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "words.h"

namespace {

struct Answer {
  int64_t id = 0;
  std::optional<std::vector<WordsLine>> lines;
};

flutter::EncodableValue Encoded(const std::vector<WordsLine>& lines) {
  flutter::EncodableList all;
  for (const auto& line : lines) {
    flutter::EncodableList box;
    box.push_back(flutter::EncodableValue(line.x));
    box.push_back(flutter::EncodableValue(line.y));
    box.push_back(flutter::EncodableValue(line.w));
    box.push_back(flutter::EncodableValue(line.h));
    flutter::EncodableMap one;
    one[flutter::EncodableValue("text")] = flutter::EncodableValue(line.text);
    one[flutter::EncodableValue("box")] = flutter::EncodableValue(box);
    all.push_back(flutter::EncodableValue(one));
  }
  return flutter::EncodableValue(all);
}

}  // namespace

WordsChannel::WordsChannel(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window),
      channel_(std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "yfme/words",
          &flutter::StandardMethodCodec::GetInstance())) {
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<Result> result) {
        if (call.method_name() != "read") {
          result->NotImplemented();
          return;
        }
        std::string path;
        if (const auto* about =
                std::get_if<flutter::EncodableMap>(call.arguments())) {
          const auto at = about->find(flutter::EncodableValue("path"));
          if (at != about->end()) {
            if (const auto* text = std::get_if<std::string>(&at->second)) {
              path = *text;
            }
          }
        }
        if (path.empty()) {
          result->Error("no_path");
          return;
        }
        const int64_t id = next_++;
        waiting_[id] = std::move(result);
        const HWND to = window_;
        std::thread([id, path, to]() {
          auto answer = std::make_unique<Answer>();
          answer->id = id;
          answer->lines = ReadWords(path);
          // The window may be gone by now. Then nobody waits for it either.
          if (PostMessage(to, kMessage, 0,
                          reinterpret_cast<LPARAM>(answer.get()))) {
            answer.release();
          }
        }).detach();
      });
}

WordsChannel::~WordsChannel() {
  channel_->SetMethodCallHandler(nullptr);
}

void WordsChannel::Done(LPARAM lparam) {
  const std::unique_ptr<Answer> answer(reinterpret_cast<Answer*>(lparam));
  const auto at = waiting_.find(answer->id);
  if (at == waiting_.end()) {
    return;
  }
  const std::unique_ptr<Result> result = std::move(at->second);
  waiting_.erase(at);
  if (answer->lines) {
    result->Success(Encoded(*answer->lines));
  } else {
    result->Error("not_read");
  }
}
