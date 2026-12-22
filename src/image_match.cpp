// Image-template matching: find a small picture (a button, an icon) on the
// screen or inside another image, for apps whose UI Automation tree is weak
// (Citrix/RDP sessions, canvas-drawn UIs, games, remote viewers).
//
// Grayscale zero-mean normalised cross-correlation (NCC), coarse-to-fine:
// both images are box-downscaled so the template is ~8+ px on its short side,
// every position is scored there, and the best coarse peaks are re-scored at
// full resolution in a small neighbourhood. Window means and variances come
// from integral images, so only the template dot product is per-pixel work.
// No OpenCV, no new dependencies: BMP is decoded here, other formats (PNG,
// JPEG, GIF, TIFF) through the Windows Imaging Component.

#ifndef R_NO_REMAP
#define R_NO_REMAP
#endif
#include <cpp11.hpp>
#include "image_match.h"
#include "winrpa_core.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <string>
#include <thread>
#include <vector>

#ifdef _WIN32
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <objbase.h>
#include <wincodec.h>
#include "mta_worker.h"
#endif

namespace winrpa {
namespace img {

namespace {

inline std::uint32_t rd_u32(const std::vector<std::uint8_t>& b, std::size_t off) {
  return static_cast<std::uint32_t>(b[off]) |
         (static_cast<std::uint32_t>(b[off + 1U]) << 8) |
         (static_cast<std::uint32_t>(b[off + 2U]) << 16) |
         (static_cast<std::uint32_t>(b[off + 3U]) << 24);
}

inline std::uint16_t rd_u16(const std::vector<std::uint8_t>& b, std::size_t off) {
  return static_cast<std::uint16_t>(
      static_cast<std::uint16_t>(b[off]) | (static_cast<std::uint16_t>(b[off + 1U]) << 8));
}

inline float luma(std::uint8_t b, std::uint8_t g, std::uint8_t r) {
  return 0.114f * static_cast<float>(b) + 0.587f * static_cast<float>(g) +
         0.299f * static_cast<float>(r);
}

bool read_file_bytes(const std::string& path, std::vector<std::uint8_t>& out, std::string& err) {
#ifdef _WIN32
  std::ifstream ifs(std::filesystem::path(winrpa::utf8_to_wide(path)), std::ios::binary);
#else
  std::ifstream ifs(path, std::ios::binary);
#endif
  if (!ifs.is_open()) {
    err = "cannot open image file '" + path + "'";
    return false;
  }
  out.assign(std::istreambuf_iterator<char>(ifs), std::istreambuf_iterator<char>());
  return true;
}

// Uncompressed 24/32-bit BMP (bottom-up or top-down).
bool decode_bmp(const std::vector<std::uint8_t>& b, Gray& out, std::string& err) {
  if (b.size() < 54U || b[0] != 'B' || b[1] != 'M') {
    err = "not a BMP file";
    return false;
  }
  const std::uint32_t data_off = rd_u32(b, 10U);
  const std::int32_t w = static_cast<std::int32_t>(rd_u32(b, 18U));
  const std::int32_t h_raw = static_cast<std::int32_t>(rd_u32(b, 22U));
  const std::uint16_t bpp = rd_u16(b, 28U);
  const std::uint32_t compression = rd_u32(b, 30U);
  if (w <= 0 || h_raw == 0) {
    err = "BMP has zero size";
    return false;
  }
  if (bpp != 24U && bpp != 32U) {
    err = "only 24- and 32-bit BMP files are supported (got " + std::to_string(bpp) + "-bit)";
    return false;
  }
  if (compression != 0U && !(compression == 3U && bpp == 32U)) {
    err = "compressed BMP files are not supported";
    return false;
  }
  const bool top_down = h_raw < 0;
  const std::int32_t h = top_down ? -h_raw : h_raw;
  const std::size_t bytes_pp = bpp / 8U;
  const std::size_t stride = ((static_cast<std::size_t>(w) * bytes_pp) + 3U) & ~std::size_t{3U};
  if (static_cast<std::size_t>(data_off) + stride * static_cast<std::size_t>(h) > b.size()) {
    err = "BMP pixel data is truncated";
    return false;
  }
  out.w = w;
  out.h = h;
  out.px.assign(static_cast<std::size_t>(w) * static_cast<std::size_t>(h), 0.0f);
  for (std::int32_t y = 0; y < h; ++y) {
    const std::int32_t src_row = top_down ? y : (h - 1 - y);
    const std::size_t row_off = data_off + stride * static_cast<std::size_t>(src_row);
    for (std::int32_t x = 0; x < w; ++x) {
      const std::size_t p = row_off + static_cast<std::size_t>(x) * bytes_pp;
      out.px[static_cast<std::size_t>(y) * static_cast<std::size_t>(w) + static_cast<std::size_t>(x)] =
          luma(b[p], b[p + 1U], b[p + 2U]);
    }
  }
  return true;
}

#ifdef _WIN32
// WIC on a short-lived MTA thread, so the caller's apartment never matters.
bool decode_wic(const std::string& path, Gray& out, std::string& err) {
  bool ok = false;
  std::thread worker([&]() {
    const HRESULT hr_init = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    {
      IWICImagingFactory* factory = nullptr;
      IWICBitmapDecoder* decoder = nullptr;
      IWICBitmapFrameDecode* frame = nullptr;
      IWICBitmapSource* converted = nullptr;
      HRESULT hr = CoCreateInstance(
          CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
          IID_IWICImagingFactory, reinterpret_cast<void**>(&factory));
      if (SUCCEEDED(hr)) {
        const std::wstring wpath = winrpa::utf8_to_wide(path);
        hr = factory->CreateDecoderFromFilename(
            wpath.c_str(), nullptr, GENERIC_READ, WICDecodeMetadataCacheOnDemand, &decoder);
      }
      if (SUCCEEDED(hr)) hr = decoder->GetFrame(0U, &frame);
      if (SUCCEEDED(hr)) hr = WICConvertBitmapSource(GUID_WICPixelFormat32bppBGRA, frame, &converted);
      UINT w = 0U;
      UINT h = 0U;
      if (SUCCEEDED(hr)) hr = converted->GetSize(&w, &h);
      if (SUCCEEDED(hr) && (w == 0U || h == 0U)) hr = E_FAIL;
      if (SUCCEEDED(hr)) {
        std::vector<std::uint8_t> bgra(static_cast<std::size_t>(w) * h * 4U);
        hr = converted->CopyPixels(nullptr, w * 4U, static_cast<UINT>(bgra.size()), bgra.data());
        if (SUCCEEDED(hr)) {
          bgra_to_gray(static_cast<int>(w), static_cast<int>(h), bgra.data(), out);
          ok = true;
        }
      }
      if (!ok) {
        char buf[96];
        std::snprintf(buf, sizeof(buf), "Windows Imaging Component could not read it (HRESULT 0x%08lX)",
                      static_cast<unsigned long>(hr));
        err = buf;
      }
      if (converted) converted->Release();
      if (frame) frame->Release();
      if (decoder) decoder->Release();
      if (factory) factory->Release();
    }
    if (SUCCEEDED(hr_init)) CoUninitialize();
  });
  worker.join();
  return ok;
}
#endif

// Integral images of value and value^2, (w+1) x (h+1).
struct Integral {
  int w = 0;
  int h = 0;
  std::vector<double> s1;
  std::vector<double> s2;
  explicit Integral(const Gray& g) : w(g.w), h(g.h) {
    const std::size_t W = static_cast<std::size_t>(w) + 1U;
    s1.assign(W * (static_cast<std::size_t>(h) + 1U), 0.0);
    s2.assign(W * (static_cast<std::size_t>(h) + 1U), 0.0);
    for (int y = 0; y < h; ++y) {
      double r1 = 0.0;
      double r2 = 0.0;
      for (int x = 0; x < w; ++x) {
        const double v = g.px[static_cast<std::size_t>(y) * w + x];
        r1 += v;
        r2 += v * v;
        s1[(y + 1) * W + (x + 1)] = s1[y * W + (x + 1)] + r1;
        s2[(y + 1) * W + (x + 1)] = s2[y * W + (x + 1)] + r2;
      }
    }
  }
  void window(int x, int y, int tw, int th, double& a, double& b) const {
    const std::size_t W = static_cast<std::size_t>(w) + 1U;
    const std::size_t x0 = static_cast<std::size_t>(x);
    const std::size_t y0 = static_cast<std::size_t>(y);
    const std::size_t x1 = x0 + static_cast<std::size_t>(tw);
    const std::size_t y1 = y0 + static_cast<std::size_t>(th);
    a = s1[y1 * W + x1] - s1[y0 * W + x1] - s1[y1 * W + x0] + s1[y0 * W + x0];
    b = s2[y1 * W + x1] - s2[y0 * W + x1] - s2[y1 * W + x0] + s2[y0 * W + x0];
  }
};

// f x f box mean starting at each pixel; output is (w-f+1) x (h-f+1).
Gray box_blur(const Gray& src, int f) {
  if (f <= 1) {
    return src;
  }
  Gray out;
  out.w = src.w - f + 1;
  out.h = src.h - f + 1;
  if (out.w <= 0 || out.h <= 0) {
    out.w = 0;
    out.h = 0;
    return out;
  }
  const Integral ii(src);
  const double inv = 1.0 / static_cast<double>(f * f);
  out.px.resize(static_cast<std::size_t>(out.w) * out.h);
  for (int y = 0; y < out.h; ++y) {
    for (int x = 0; x < out.w; ++x) {
      double a = 0.0;
      double b = 0.0;
      ii.window(x, y, f, f, a, b);
      out.px[static_cast<std::size_t>(y) * out.w + x] = static_cast<float>(a * inv);
    }
  }
  return out;
}

// Run work(y0, y1) over [0, rows) on up to 8 threads when it is worth it.
template <typename Fn>
void parallel_rows(int rows, double cost, Fn work) {
  unsigned n_threads = std::max(1U, std::min(8U, std::thread::hardware_concurrency()));
  if (cost < 2e6 || rows < 2) n_threads = 1U;
  if (n_threads == 1U) {
    work(0, rows);
    return;
  }
  std::vector<std::thread> pool;
  const int chunk = (rows + static_cast<int>(n_threads) - 1) / static_cast<int>(n_threads);
  for (unsigned k = 0; k < n_threads; ++k) {
    const int y0 = static_cast<int>(k) * chunk;
    const int y1 = std::min(rows, y0 + chunk);
    if (y0 >= y1) break;
    pool.emplace_back(work, y0, y1);
  }
  for (auto& th : pool) th.join();
}

struct Template {
  int w = 0;
  int h = 0;
  std::vector<float> zm;  // zero-mean template
  double norm = 0.0;      // sqrt(sum zm^2)
  explicit Template(const Gray& t) : w(t.w), h(t.h) {
    double mean = 0.0;
    for (float v : t.px) mean += v;
    mean /= static_cast<double>(t.px.size());
    zm.resize(t.px.size());
    double ss = 0.0;
    for (std::size_t i = 0; i < t.px.size(); ++i) {
      zm[i] = static_cast<float>(t.px[i] - mean);
      ss += static_cast<double>(zm[i]) * zm[i];
    }
    norm = std::sqrt(ss);
  }
};

inline double ncc_at(const Gray& img, const Integral& ii, const Template& t, int x, int y) {
  const double n = static_cast<double>(t.w) * t.h;
  double a = 0.0;
  double b = 0.0;
  ii.window(x, y, t.w, t.h, a, b);
  const double var = b - a * a / n;
  if (var <= 1e-6 * n) {
    return 0.0;  // flat window: no structure to correlate with
  }
  double dot = 0.0;
  for (int ty = 0; ty < t.h; ++ty) {
    const float* ir = &img.px[static_cast<std::size_t>(y + ty) * img.w + static_cast<std::size_t>(x)];
    const float* tr = &t.zm[static_cast<std::size_t>(ty) * t.w];
    float acc = 0.0f;
    for (int tx = 0; tx < t.w; ++tx) acc += ir[tx] * tr[tx];
    dot += acc;
  }
  return dot / (t.norm * std::sqrt(var));
}

// Score every position; parallel over rows.
std::vector<float> score_map(const Gray& img, const Template& t) {
  const int ow = img.w - t.w + 1;
  const int oh = img.h - t.h + 1;
  std::vector<float> out(static_cast<std::size_t>(ow) * static_cast<std::size_t>(oh), 0.0f);
  const Integral ii(img);
  parallel_rows(oh, static_cast<double>(ow) * oh * t.w * t.h, [&](int y0, int y1) {
    for (int y = y0; y < y1; ++y) {
      for (int x = 0; x < ow; ++x) {
        out[static_cast<std::size_t>(y) * ow + x] = static_cast<float>(ncc_at(img, ii, t, x, y));
      }
    }
  });
  return out;
}

struct Peak {
  int x;
  int y;
  double score;
};

// Greedy non-maximum suppression: keep the best, drop anything whose box
// overlaps a kept one by more than `max_overlap` of the template area.
std::vector<Peak> nms(std::vector<Peak> peaks, int tw, int th, double max_overlap, std::size_t keep) {
  std::sort(peaks.begin(), peaks.end(), [](const Peak& a, const Peak& b) { return a.score > b.score; });
  std::vector<Peak> out;
  const double area = static_cast<double>(tw) * th;
  for (const Peak& p : peaks) {
    bool clash = false;
    for (const Peak& q : out) {
      const int ox = std::max(0, std::min(p.x, q.x) + tw - std::max(p.x, q.x));
      const int oy = std::max(0, std::min(p.y, q.y) + th - std::max(p.y, q.y));
      if (static_cast<double>(ox) * oy > max_overlap * area) {
        clash = true;
        break;
      }
    }
    if (!clash) {
      out.push_back(p);
      if (out.size() >= keep) break;
    }
  }
  return out;
}

}  // namespace

void bgra_to_gray(int w, int h, const std::uint8_t* bgra, Gray& out) {
  out.w = w;
  out.h = h;
  out.px.resize(static_cast<std::size_t>(w) * static_cast<std::size_t>(h));
  for (std::size_t i = 0; i < out.px.size(); ++i) {
    out.px[i] = luma(bgra[i * 4U], bgra[i * 4U + 1U], bgra[i * 4U + 2U]);
  }
}

bool load_gray(const std::string& path, Gray& out, std::string& err) {
  std::vector<std::uint8_t> bytes;
  if (!read_file_bytes(path, bytes, err)) {
    return false;
  }
  if (bytes.size() >= 2U && bytes[0] == 'B' && bytes[1] == 'M') {
    std::string bmp_err;
    if (decode_bmp(bytes, out, bmp_err)) {
      return true;
    }
#ifndef _WIN32
    err = "'" + path + "': " + bmp_err;
    return false;
#endif
  }
#ifdef _WIN32
  std::string wic_err;
  if (decode_wic(path, out, wic_err)) {
    return true;
  }
  err = "'" + path + "': " + wic_err;
  return false;
#else
  err = "'" + path + "': only BMP images can be read on this platform";
  return false;
#endif
}

Gray crop(const Gray& src, int x, int y, int w, int h) {
  Gray out;
  const int x0 = std::max(0, x);
  const int y0 = std::max(0, y);
  const int x1 = std::min(src.w, x + w);
  const int y1 = std::min(src.h, y + h);
  if (x1 <= x0 || y1 <= y0) {
    return out;
  }
  out.w = x1 - x0;
  out.h = y1 - y0;
  out.px.resize(static_cast<std::size_t>(out.w) * out.h);
  for (int yy = 0; yy < out.h; ++yy) {
    std::memcpy(&out.px[static_cast<std::size_t>(yy) * out.w],
                &src.px[static_cast<std::size_t>(y0 + yy) * src.w + x0],
                sizeof(float) * static_cast<std::size_t>(out.w));
  }
  return out;
}

std::vector<Match> find_template(const Gray& img, const Gray& tpl, double threshold,
                                 int max_results, std::string& err) {
  std::vector<Match> result;
  if (tpl.w < 3 || tpl.h < 3) {
    err = "template must be at least 3 x 3 pixels";
    return result;
  }
  if (tpl.w > img.w || tpl.h > img.h) {
    return result;  // cannot fit: no match
  }
  const Template full_t(tpl);
  if (full_t.norm < 1e-3 * std::sqrt(static_cast<double>(tpl.w) * tpl.h)) {
    err = "template is a flat colour with no contrast; crop it so it includes an edge, text or icon";
    return result;
  }
  const std::size_t keep = static_cast<std::size_t>(std::max(1, max_results));

  // Coarse factor: the largest f in {1, 2, 4, 8} that still leaves >= 6
  // samples along the template's short side.
  int f = 1;
  while (f < 8 && std::min(tpl.w, tpl.h) / (f * 2) >= 6) f *= 2;

  std::vector<Peak> candidates;
  if (f == 1) {
    const std::vector<float> sm = score_map(img, full_t);
    const int ow = img.w - tpl.w + 1;
    const int oh = img.h - tpl.h + 1;
    for (int y = 0; y < oh; ++y) {
      for (int x = 0; x < ow; ++x) {
        const float s = sm[static_cast<std::size_t>(y) * ow + x];
        if (s >= threshold) candidates.push_back({x, y, s});
      }
    }
  } else {
    // Coarse pass: box-blur both images by f, then correlate the template's
    // blurred samples taken every f pixels, at positions every g = f/2
    // pixels. Blurring makes the score smooth over ~f pixels, so the grid
    // cannot step over a match whatever its alignment.
    const int g = f / 2;
    const Gray bimg = box_blur(img, f);
    const Gray btpl = box_blur(tpl, f);
    std::vector<int> offs;
    std::vector<float> tz;
    double tmean = 0.0;
    for (int ty = 0; ty < btpl.h; ty += f) {
      for (int tx = 0; tx < btpl.w; tx += f) {
        offs.push_back(ty * bimg.w + tx);
        tz.push_back(btpl.px[static_cast<std::size_t>(ty) * btpl.w + tx]);
        tmean += tz.back();
      }
    }
    const double ns = static_cast<double>(tz.size());
    tmean /= ns;
    double tss = 0.0;
    for (float& v : tz) {
      v = static_cast<float>(v - tmean);
      tss += static_cast<double>(v) * v;
    }
    const double tnorm = std::sqrt(tss);
    const int gw = (img.w - tpl.w) / g + 1;
    const int gh = (img.h - tpl.h) / g + 1;
    std::vector<float> sm(static_cast<std::size_t>(gw) * gh, 0.0f);
    if (tnorm > 1e-6) {
      parallel_rows(gh, static_cast<double>(gw) * gh * ns, [&](int r0, int r1) {
        for (int gy = r0; gy < r1; ++gy) {
          for (int gx = 0; gx < gw; ++gx) {
            const float* base = &bimg.px[static_cast<std::size_t>(gy * g) * bimg.w + static_cast<std::size_t>(gx * g)];
            double s1 = 0.0;
            double s2 = 0.0;
            double dot = 0.0;
            for (std::size_t k = 0; k < offs.size(); ++k) {
              const double v = base[offs[k]];
              s1 += v;
              s2 += v * v;
              dot += v * tz[k];
            }
            const double var = s2 - s1 * s1 / ns;
            sm[static_cast<std::size_t>(gy) * gw + gx] =
                var > 1e-6 * ns ? static_cast<float>(dot / (tnorm * std::sqrt(var))) : 0.0f;
          }
        }
      });
    }
    std::vector<Peak> coarse;
    for (int gy = 0; gy < gh; ++gy) {
      for (int gx = 0; gx < gw; ++gx) {
        const float s = sm[static_cast<std::size_t>(gy) * gw + gx];
        if (s < 0.1f) continue;
        bool is_max = true;
        for (int dy = -1; dy <= 1 && is_max; ++dy) {
          for (int dx = -1; dx <= 1; ++dx) {
            const int nx = gx + dx;
            const int ny = gy + dy;
            if ((dx || dy) && nx >= 0 && ny >= 0 && nx < gw && ny < gh &&
                sm[static_cast<std::size_t>(ny) * gw + nx] > s) {
              is_max = false;
              break;
            }
          }
        }
        if (is_max) coarse.push_back({gx * g, gy * g, s});
      }
    }
    // Refine the strongest coarse peaks at full resolution.
    coarse = nms(coarse, tpl.w, tpl.h, 0.5, std::max<std::size_t>(keep * 4U, 32U));
    const Integral ii(img);
    const int max_x = img.w - tpl.w;
    const int max_y = img.h - tpl.h;
    for (const Peak& c : coarse) {
      Peak best{0, 0, -2.0};
      for (int y = std::max(0, c.y - g); y <= std::min(max_y, c.y + g); ++y) {
        for (int x = std::max(0, c.x - g); x <= std::min(max_x, c.x + g); ++x) {
          const double sc = ncc_at(img, ii, full_t, x, y);
          if (sc > best.score) best = {x, y, sc};
        }
      }
      if (best.score >= threshold) candidates.push_back(best);
    }
  }

  for (const Peak& p : nms(candidates, tpl.w, tpl.h, 0.5, keep)) {
    result.push_back({p.x, p.y, tpl.w, tpl.h, p.score});
  }
  return result;
}

#ifdef _WIN32
bool blit_screen(void* dst_ptr, int x, int y, int w, int h) {
  HDC dst = static_cast<HDC>(dst_ptr);
  const int vx = GetSystemMetrics(SM_XVIRTUALSCREEN);
  const int vy = GetSystemMetrics(SM_YVIRTUALSCREEN);
  const int vw = GetSystemMetrics(SM_CXVIRTUALSCREEN);
  const int vh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
  // The same metrics in physical pixels, read under a per-monitor-aware thread context.
  DPI_AWARENESS_CONTEXT old = SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  if (old == nullptr) {
    old = SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE);
  }
  const int pvx = GetSystemMetrics(SM_XVIRTUALSCREEN);
  const int pvy = GetSystemMetrics(SM_YVIRTUALSCREEN);
  const int pvw = GetSystemMetrics(SM_CXVIRTUALSCREEN);
  const int pvh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
  bool ok = false;
  HDC screen = GetDC(nullptr);
  if (screen != nullptr) {
    if (old == nullptr || vw <= 0 || vh <= 0 || (pvx == vx && pvy == vy && pvw == vw && pvh == vh)) {
      ok = BitBlt(dst, 0, 0, w, h, screen, x, y, SRCCOPY | CAPTUREBLT) != 0;
    } else {
      // One scale factor for the whole virtual screen: checked on a single monitor only.
      const double sx = static_cast<double>(pvw) / vw;
      const double sy = static_cast<double>(pvh) / vh;
      const int px = pvx + static_cast<int>(std::lround((x - vx) * sx));
      const int py = pvy + static_cast<int>(std::lround((y - vy) * sy));
      const int pw = std::max(1, static_cast<int>(std::lround(w * sx)));
      const int ph = std::max(1, static_cast<int>(std::lround(h * sy)));
      SetStretchBltMode(dst, HALFTONE);
      SetBrushOrgEx(dst, 0, 0, nullptr);
      ok = StretchBlt(dst, 0, 0, w, h, screen, px, py, pw, ph, SRCCOPY | CAPTUREBLT) != 0;
    }
    ReleaseDC(nullptr, screen);
  }
  if (old != nullptr) {
    SetThreadDpiAwarenessContext(old);
  }
  return ok;
}

bool capture_screen_bgra(int& x, int& y, int& w, int& h, std::vector<std::uint8_t>& bgra,
                         std::string& err) {
  const int vx = GetSystemMetrics(SM_XVIRTUALSCREEN);
  const int vy = GetSystemMetrics(SM_YVIRTUALSCREEN);
  const int vw = GetSystemMetrics(SM_CXVIRTUALSCREEN);
  const int vh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
  if (w <= 0 || h <= 0) {
    x = vx;
    y = vy;
    w = vw;
    h = vh;
  }
  const int x0 = std::max(x, vx);
  const int y0 = std::max(y, vy);
  const int x1 = std::min(x + w, vx + vw);
  const int y1 = std::min(y + h, vy + vh);
  if (x1 <= x0 || y1 <= y0) {
    err = "the capture region lies outside the virtual screen";
    return false;
  }
  x = x0;
  y = y0;
  w = x1 - x0;
  h = y1 - y0;

  HDC screen = GetDC(nullptr);
  if (screen == nullptr) {
    err = "GetDC(nullptr) failed";
    return false;
  }
  HDC mem = CreateCompatibleDC(screen);
  BITMAPINFO bmi{};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = w;
  bmi.bmiHeader.biHeight = -h;
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;
  void* bits = nullptr;
  HBITMAP hbm = mem ? CreateDIBSection(screen, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0U) : nullptr;
  bool ok = false;
  if (hbm != nullptr && bits != nullptr) {
    HGDIOBJ old = SelectObject(mem, hbm);
    ok = blit_screen(mem, x, y, w, h);
    if (ok) {
      const std::uint8_t* p = static_cast<const std::uint8_t*>(bits);
      bgra.assign(p, p + static_cast<std::size_t>(w) * h * 4U);
      // Opaque alpha: the scaled copy (StretchBlt) need not leave it set, and OCR's upscale
      // read no words at all from such a capture.
      for (std::size_t i = 3U; i < bgra.size(); i += 4U) bgra[i] = 0xFFU;
    }
    SelectObject(mem, old);
  }
  if (!ok) {
    err = "screen capture failed (Win32 error " + std::to_string(GetLastError()) + ")";
  }
  if (hbm) DeleteObject(hbm);
  if (mem) DeleteDC(mem);
  ReleaseDC(nullptr, screen);
  return ok;
}

bool write_bmp(const std::string& path, int w, int h, const std::vector<std::uint8_t>& bgra,
               std::string& err) {
  const auto bytes = winrpa::encode_bgr_bmp(w, h, bgra.data());
  if (bytes.empty()) {
    err = "BMP encoding failed";
    return false;
  }
  std::ofstream ofs(std::filesystem::path(winrpa::utf8_to_wide(path)), std::ios::binary | std::ios::trunc);
  if (!ofs.is_open()) {
    err = "cannot open '" + path + "' for writing";
    return false;
  }
  ofs.write(reinterpret_cast<const char*>(bytes.data()), static_cast<std::streamsize>(bytes.size()));
  if (!ofs.good()) {
    err = "failed writing '" + path + "'";
    return false;
  }
  return true;
}
#endif

}  // namespace img
}  // namespace winrpa

// region: integer c(x, y, width, height); width/height <= 0 means "everything".
// haystack_path "" = the live screen (coordinates are screen pixels).
[[cpp11::register]]
cpp11::writable::list cpp_image_find(std::string template_path,
                                     std::string haystack_path,
                                     cpp11::integers region,
                                     double threshold,
                                     int max_results) {
  using namespace cpp11::literals;
  winrpa::img::Gray tpl;
  std::string err;
  if (!winrpa::img::load_gray(template_path, tpl, err)) {
    cpp11::stop("Cannot read template image %s.", err.c_str());
  }
  int rx = region.size() >= 4 ? region[0] : 0;
  int ry = region.size() >= 4 ? region[1] : 0;
  int rw = region.size() >= 4 ? region[2] : 0;
  int rh = region.size() >= 4 ? region[3] : 0;

  winrpa::img::Gray hay;
  if (haystack_path.empty()) {
#ifdef _WIN32
    std::vector<std::uint8_t> bgra;
    if (!winrpa::img::capture_screen_bgra(rx, ry, rw, rh, bgra, err)) {
      cpp11::stop("Cannot capture the screen: %s.", err.c_str());
    }
    winrpa::img::bgra_to_gray(rw, rh, bgra.data(), hay);
#else
    winrpa::require_windows_or_stop("rpa_find_image() on the live screen");
#endif
  } else {
    winrpa::img::Gray full;
    if (!winrpa::img::load_gray(haystack_path, full, err)) {
      cpp11::stop("Cannot read haystack image %s.", err.c_str());
    }
    if (rw <= 0 || rh <= 0) {
      rx = 0;
      ry = 0;
      hay = std::move(full);
    } else {
      rx = std::max(0, rx);
      ry = std::max(0, ry);
      hay = winrpa::img::crop(full, rx, ry, rw, rh);
    }
  }

  std::vector<winrpa::img::Match> found;
  if (hay.w > 0 && hay.h > 0) {
    found = winrpa::img::find_template(hay, tpl, threshold, max_results, err);
    if (!err.empty()) {
      cpp11::stop("%s.", err.c_str());
    }
  }
  const R_xlen_t n = static_cast<R_xlen_t>(found.size());
  cpp11::writable::integers xs(n), ys(n), ws(n), hs(n);
  cpp11::writable::doubles scores(n);
  for (R_xlen_t i = 0; i < n; ++i) {
    const auto& m = found[static_cast<std::size_t>(i)];
    xs[i] = m.x + rx;
    ys[i] = m.y + ry;
    ws[i] = m.w;
    hs[i] = m.h;
    scores[i] = m.score;
  }
  return cpp11::writable::list({
      "x"_nm = xs,
      "y"_nm = ys,
      "width"_nm = ws,
      "height"_nm = hs,
      "score"_nm = scores,
      "template_width"_nm = tpl.w,
      "template_height"_nm = tpl.h
  });
}

[[cpp11::register]]
std::string cpp_capture_region_bmp(int x, int y, int width, int height, std::string out_path) {
#ifdef _WIN32
  std::vector<std::uint8_t> bgra;
  std::string err;
  int rx = x;
  int ry = y;
  int rw = width;
  int rh = height;
  if (rw <= 0 || rh <= 0) {
    cpp11::stop("'region' width and height must be positive.");
  }
  if (!winrpa::img::capture_screen_bgra(rx, ry, rw, rh, bgra, err) ||
      !winrpa::img::write_bmp(out_path, rw, rh, bgra, err)) {
    cpp11::stop("Region capture failed: %s.", err.c_str());
  }
  return out_path;
#else
  (void)x;
  (void)y;
  (void)width;
  (void)height;
  (void)out_path;
  winrpa::require_windows_or_stop("cpp_capture_region_bmp()");
  return "";
#endif
}
