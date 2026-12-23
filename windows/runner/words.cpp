#include "words.h"

#include <windows.h>

#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Globalization.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Media.Ocr.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Storage.h>

#include <algorithm>
#include <cmath>

namespace {

namespace imaging = winrt::Windows::Graphics::Imaging;
namespace ocr = winrt::Windows::Media::Ocr;
namespace storage = winrt::Windows::Storage;

// Windows opens only plain paths this way: C:\a\b or \\server\a.
std::wstring Plain(const std::string& path) {
  std::wstring wide(winrt::to_hstring(path));
  std::replace(wide.begin(), wide.end(), L'/', L'\\');
  const std::wstring server = L"\\\\?\\UNC\\";
  const std::wstring any = L"\\\\?\\";
  if (wide.compare(0, server.size(), server) == 0) {
    return L"\\\\" + wide.substr(server.size());
  }
  if (wide.compare(0, any.size(), any) == 0) {
    return wide.substr(any.size());
  }
  return wide;
}

imaging::SoftwareBitmap Open(const std::string& path) {
  const auto file =
      storage::StorageFile::GetFileFromPathAsync(winrt::hstring(Plain(path)))
          .get();
  const auto stream = file.OpenAsync(storage::FileAccessMode::Read).get();
  const auto decoder = imaging::BitmapDecoder::CreateAsync(stream).get();
  const uint32_t width = decoder.PixelWidth();
  const uint32_t height = decoder.PixelHeight();
  const uint32_t longest = (std::max)(width, height);
  const uint32_t most = ocr::OcrEngine::MaxImageDimension();
  imaging::BitmapTransform transform;
  if (longest > most) {
    const double part = static_cast<double>(most) / longest;
    transform.InterpolationMode(imaging::BitmapInterpolationMode::Fant);
    transform.ScaledWidth(
        (std::max)(1u, static_cast<uint32_t>(std::floor(width * part))));
    transform.ScaledHeight(
        (std::max)(1u, static_cast<uint32_t>(std::floor(height * part))));
  }
  // Turned as the camera noted.
  return decoder
      .GetSoftwareBitmapAsync(imaging::BitmapPixelFormat::Bgra8,
                              imaging::BitmapAlphaMode::Premultiplied,
                              transform,
                              imaging::ExifOrientationMode::RespectExifOrientation,
                              imaging::ColorManagementMode::DoNotColorManage)
      .get();
}

std::vector<WordsLine> Read(const std::string& path) {
  // It reads the languages of the person's own settings.
  const auto engine = ocr::OcrEngine::TryCreateFromUserProfileLanguages();
  if (!engine) {
    return {};
  }
  imaging::SoftwareBitmap picture{nullptr};
  try {
    picture = Open(path);
  } catch (const winrt::hresult_error&) {
    // A kind of picture that this Windows does not know.
    return {};
  }
  const double width = picture.PixelWidth();
  const double height = picture.PixelHeight();
  if (width <= 0 || height <= 0) {
    return {};
  }
  const auto found = engine.RecognizeAsync(picture).get();
  // The places are those on a picture that was turned until the lines were
  // straight. This turns them back around the middle.
  double angle = 0;
  if (const auto turned = found.TextAngle()) {
    angle = turned.Value() * 3.14159265358979323846 / 180.0;
  }
  const double cosine = std::cos(angle);
  const double sine = std::sin(angle);

  std::vector<WordsLine> lines;
  for (const auto& line : found.Lines()) {
    double left = 0;
    double top = 0;
    double right = 0;
    double bottom = 0;
    bool first = true;
    for (const auto& word : line.Words()) {
      const auto at = word.BoundingRect();
      const double word_right = static_cast<double>(at.X) + at.Width;
      const double word_bottom = static_cast<double>(at.Y) + at.Height;
      left = first ? at.X : (std::min)(left, static_cast<double>(at.X));
      top = first ? at.Y : (std::min)(top, static_cast<double>(at.Y));
      right = first ? word_right : (std::max)(right, word_right);
      bottom = first ? word_bottom : (std::max)(bottom, word_bottom);
      first = false;
    }
    if (first) {
      continue;
    }
    const double from_middle_x = (left + right - width) / 2;
    const double from_middle_y = (top + bottom - height) / 2;
    const double x = width / 2 + from_middle_x * cosine - from_middle_y * sine;
    const double y = height / 2 + from_middle_x * sine + from_middle_y * cosine;
    WordsLine out;
    out.text = winrt::to_string(line.Text());
    out.w = (right - left) / width;
    out.h = (bottom - top) / height;
    out.x = x / width - out.w / 2;
    out.y = y / height - out.h / 2;
    lines.push_back(out);
  }
  return lines;
}

}  // namespace

std::optional<std::vector<WordsLine>> ReadWords(const std::string& path) {
  try {
    // Everything of Windows' own is let go before the thread leaves it.
    winrt::init_apartment(winrt::apartment_type::multi_threaded);
  } catch (...) {
    return std::nullopt;
  }
  std::optional<std::vector<WordsLine>> lines;
  try {
    lines = Read(path);
  } catch (...) {
    lines = std::nullopt;
  }
  winrt::uninit_apartment();
  return lines;
}
