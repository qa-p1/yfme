#ifndef RUNNER_WORDS_H_
#define RUNNER_WORDS_H_

#include <optional>
#include <string>
#include <vector>

// One line of a picture, and where it stands: parts of the picture, from the
// top left.
struct WordsLine {
  std::string text;
  double x = 0;
  double y = 0;
  double w = 0;
  double h = 0;
};

// Reads a picture with Windows' own reader, on this computer alone. It takes a
// while and waits, so never on the thread of a window. The path is UTF-8.
// Empty when Windows has no reader for any language of the person or the
// picture could not be opened; nothing when something else went wrong.
std::optional<std::vector<WordsLine>> ReadWords(const std::string& path);

#endif  // RUNNER_WORDS_H_
