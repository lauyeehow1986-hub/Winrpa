#ifndef WINRPA_IMAGE_MATCH_H
#define WINRPA_IMAGE_MATCH_H

#include <cstdint>
#include <string>
#include <vector>

namespace winrpa {
namespace img {

// Grayscale image, row-major, top-down.
struct Gray {
  int w = 0;
  int h = 0;
  std::vector<float> px;
};

struct Match {
  int x;
  int y;
  int w;
  int h;
  double score;
};

void bgra_to_gray(int w, int h, const std::uint8_t* bgra, Gray& out);
bool load_gray(const std::string& path, Gray& out, std::string& err);
Gray crop(const Gray& src, int x, int y, int w, int h);
std::vector<Match> find_template(const Gray& img, const Gray& tpl, double threshold,
                                 int max_results, std::string& err);

#ifdef _WIN32
// Clips (x, y, w, h) to the virtual screen in place; w/h <= 0 means all of it.
bool capture_screen_bgra(int& x, int& y, int& w, int& h, std::vector<std::uint8_t>& bgra,
                         std::string& err);
bool write_bmp(const std::string& path, int w, int h, const std::vector<std::uint8_t>& bgra,
               std::string& err);
// Copies the screen rectangle (x, y, w, h), given in the calling thread's coordinates, into the
// w x h bitmap selected in the memory DC `dst` (an HDC). When the thread's screen coordinates are
// scaled (a DPI-unaware or system-aware thread at another display scale), the screen DC still
// hands out physical pixels, so the matching physical rectangle is copied and scaled to w x h.
bool blit_screen(void* dst, int x, int y, int w, int h);
#endif

}  // namespace img
}  // namespace winrpa

#endif  // WINRPA_IMAGE_MATCH_H
