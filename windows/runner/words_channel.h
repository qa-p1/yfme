#ifndef RUNNER_WORDS_CHANNEL_H_
#define RUNNER_WORDS_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <cstdint>
#include <map>
#include <memory>

// Answers what `lib/system/words_reader.dart` asks. Reading goes on beside the
// window, and the answer comes back to it as a message.
class WordsChannel {
 public:
  static constexpr UINT kMessage = WM_APP + 0x59;

  WordsChannel(flutter::BinaryMessenger* messenger, HWND window);
  ~WordsChannel();

  WordsChannel(const WordsChannel&) = delete;
  WordsChannel& operator=(const WordsChannel&) = delete;

  // For each kMessage that the window gets.
  void Done(LPARAM lparam);

 private:
  using Result = flutter::MethodResult<flutter::EncodableValue>;

  HWND window_;
  // Only the thread of the window touches these.
  int64_t next_ = 0;
  std::map<int64_t, std::unique_ptr<Result>> waiting_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_WORDS_CHANNEL_H_
