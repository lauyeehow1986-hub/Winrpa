// OCR text find and readback through the OCR engine built into Windows 10/11
// (Windows.Media.Ocr), for UIs that UI Automation cannot see into: Citrix and
// RDP sessions, VNC viewers, Dear ImGui / Kivy / canvas-drawn apps, Swing
// without the Java Access Bridge, owner-drawn grid cells.
//
// No new dependencies and no package identity needed: the engine is reached
// through its WinRT ABI from plain COM. Rtools ships no headers for
// Windows.Media.Ocr, so the few interfaces used are declared here with the
// IIDs and method order of the Windows SDK's windows.media.ocr.idl and
// windows.graphics.imaging.interop.idl. Generic interfaces (IAsyncOperation<T>,
// IVectorView<T>) are called through their fixed vtable layout, so their
// parameterised IIDs are never needed.
//
// The image is captured with the same GDI capture as rpa_find_image() (or read
// from a file through WIC), optionally upscaled with WIC (small UI fonts read
// far better at 2x), wrapped as a SoftwareBitmap by
// ISoftwareBitmapNativeFactory::CreateFromWICBitmap, and recognised on the
// MTA COM worker. Word rectangles come back in screen (or image) pixels.

#ifndef R_NO_REMAP
#define R_NO_REMAP
#endif
#include <cpp11.hpp>
#include "winrpa_core.h"

#include <cmath>
#include <cstdio>
#include <cstring>
#include <algorithm>
#include <string>
#include <unordered_map>
#include <vector>

#ifdef _WIN32
#include "image_match.h"
#include "mta_worker.h"
#include <inspectable.h>
#include <roapi.h>
#include <winstring.h>
#include <wincodec.h>

namespace winrpa {
namespace ocr {

// ---- WinRT ABI declarations (layout per the Windows SDK IDL) -----------------------------
//
// Keep these in a named namespace: not an anonymous one, and not inside a function. The objects
// are implemented in Windows DLLs, but for a type that is local to this file GCC assumes it can
// see every implementation. It finds none, so at -O2 it turns the calls into traps and R crashes
// (a -O0 development build works, which hides the problem).
namespace abi {

struct WRect {
  float X, Y, Width, Height;
};

// IAsyncInfo: {00000036-0000-0000-C000-000000000046}
const IID kIID_IAsyncInfo = {0x00000036, 0x0000, 0x0000, {0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}};
struct IAsyncInfoAbi : public IInspectable {
  virtual HRESULT STDMETHODCALLTYPE get_Id(UINT32* id) = 0;
  virtual HRESULT STDMETHODCALLTYPE get_Status(int* status) = 0;  // 0 started, 1 completed, 2 canceled, 3 error
  virtual HRESULT STDMETHODCALLTYPE get_ErrorCode(HRESULT* code) = 0;
  virtual HRESULT STDMETHODCALLTYPE Cancel() = 0;
  virtual HRESULT STDMETHODCALLTYPE Close() = 0;
};

// IAsyncOperation<T*>: put_Completed, get_Completed, GetResults.
struct IAsyncOperationAbi : public IInspectable {
  virtual HRESULT STDMETHODCALLTYPE put_Completed(IUnknown* handler) = 0;
  virtual HRESULT STDMETHODCALLTYPE get_Completed(IUnknown** handler) = 0;
  virtual HRESULT STDMETHODCALLTYPE GetResults(IInspectable** result) = 0;
};

// IVectorView<T*>: GetAt, get_Size, IndexOf, GetMany.
struct IVectorViewAbi : public IInspectable {
  virtual HRESULT STDMETHODCALLTYPE GetAt(UINT32 index, IInspectable** item) = 0;
  virtual HRESULT STDMETHODCALLTYPE get_Size(UINT32* size) = 0;
};

// Windows.Globalization.ILanguageFactory {9B0252AC-0C27-44F8-B792-9793FB66C63E}
const IID kIID_ILanguageFactory = {0x9B0252AC, 0x0C27, 0x44F8, {0xB7, 0x92, 0x97, 0x93, 0xFB, 0x66, 0xC6, 0x3E}};
struct ILanguageFactoryAbi : public IInspectable {
  virtual HRESULT STDMETHODCALLTYPE CreateLanguage(HSTRING tag, IInspectable** language) = 0;
};

// Windows.Globalization.ILanguage {EA79A752-F7C2-4265-B1BD-C4DEC4E4F080}; only its first method.
const IID kIID_ILanguage = {0xEA79A752, 0xF7C2, 0x4265, {0xB1, 0xBD, 0xC4, 0xDE, 0xC4, 0xE4, 0xF0, 0x80}};
struct ILanguageAbi : public IInspectable {
  virtual HRESULT STDMETHODCALLTYPE get_LanguageTag(HSTRING* value) = 0;
};

// Windows.Media.Ocr.IOcrEngineStatics {5BFFA85A-3384-3540-9940-699120D428A8}
const IID kIID_IOcrEngineStatics = {0x5BFFA85A, 0x3384, 0x3540, {0x99, 0x40, 0x69, 0x91, 0x20, 0xD4, 0x28, 0xA8}};
struct IOcrEngineStaticsAbi : public IInspectable {
  virtual HRESULT STDMETHODCALLTYPE get_MaxImageDimension(UINT32* value) = 0;
  virtual HRESULT STDMETHODCALLTYPE get_AvailableRecognizerLanguages(IInspectable** value) = 0;
  virtual HRESULT STDMETHODCALLTYPE IsLanguageSupported(IInspectable* language, boolean* result) = 0;
  virtual HRESULT STDMETHODCALLTYPE TryCreateFromLanguage(IInspectable* language, IInspectable** engine) = 0;
  virtual HRESULT STDMETHODCALLTYPE TryCreateFromUserProfileLanguages(IInspectable** engine) = 0;
};

// IOcrEngine {5A14BC41-5B76-3140-B680-8825562683AC}
const IID kIID_IOcrEngine = {0x5A14BC41, 0x5B76, 0x3140, {0xB6, 0x80, 0x88, 0x25, 0x56, 0x26, 0x83, 0xAC}};
struct IOcrEngineAbi : public IInspectable {
  virtual HRESULT STDMETHODCALLTYPE RecognizeAsync(IInspectable* bitmap, IAsyncOperationAbi** op) = 0;
  virtual HRESULT STDMETHODCALLTYPE get_RecognizerLanguage(IInspectable** language) = 0;
};

// IOcrResult {9BD235B2-175B-3D6A-92E2-388C206E2F63}
const IID kIID_IOcrResult = {0x9BD235B2, 0x175B, 0x3D6A, {0x92, 0xE2, 0x38, 0x8C, 0x20, 0x6E, 0x2F, 0x63}};
struct IOcrResultAbi : public IInspectable {
  virtual HRESULT STDMETHODCALLTYPE get_Lines(IVectorViewAbi** lines) = 0;
  virtual HRESULT STDMETHODCALLTYPE get_TextAngle(IInspectable** angle) = 0;
  virtual HRESULT STDMETHODCALLTYPE get_Text(HSTRING* text) = 0;
};

// IOcrLine {0043A16F-E31F-3A24-899C-D444BD088124}
const IID kIID_IOcrLine = {0x0043A16F, 0xE31F, 0x3A24, {0x89, 0x9C, 0xD4, 0x44, 0xBD, 0x08, 0x81, 0x24}};
struct IOcrLineAbi : public IInspectable {
  virtual HRESULT STDMETHODCALLTYPE get_Words(IVectorViewAbi** words) = 0;
  virtual HRESULT STDMETHODCALLTYPE get_Text(HSTRING* text) = 0;
};

// IOcrWord {3C2A477A-5CD9-3525-BA2A-23D1E0A68A1D}
const IID kIID_IOcrWord = {0x3C2A477A, 0x5CD9, 0x3525, {0xBA, 0x2A, 0x23, 0xD1, 0xE0, 0xA6, 0x8A, 0x1D}};
struct IOcrWordAbi : public IInspectable {
  virtual HRESULT STDMETHODCALLTYPE get_BoundingRect(WRect* rect) = 0;
  virtual HRESULT STDMETHODCALLTYPE get_Text(HSTRING* text) = 0;
};

// ISoftwareBitmap {689E0708-7EEF-483F-963F-DA938818E073}
const IID kIID_ISoftwareBitmap = {0x689E0708, 0x7EEF, 0x483F, {0x96, 0x3F, 0xDA, 0x93, 0x88, 0x18, 0xE0, 0x73}};
// ISoftwareBitmapNativeFactory {C3C181EC-2914-4791-AF02-02D224A10B43},
// CLSID_SoftwareBitmapNativeFactory {84E65691-8602-4A84-BE46-708BE9CD4B74}
const IID kIID_ISoftwareBitmapNativeFactory = {0xC3C181EC, 0x2914, 0x4791, {0xAF, 0x02, 0x02, 0xD2, 0x24, 0xA1, 0x0B, 0x43}};
const CLSID kCLSID_SoftwareBitmapNativeFactory = {0x84E65691, 0x8602, 0x4A84, {0xBE, 0x46, 0x70, 0x8B, 0xE9, 0xCD, 0x4B, 0x74}};
struct ISoftwareBitmapNativeFactoryAbi : public IInspectable {
  virtual HRESULT STDMETHODCALLTYPE CreateFromWICBitmap(IWICBitmap* data, BOOL forceReadOnly, REFIID riid, void** ppv) = 0;
};

}  // namespace abi

using namespace abi;

namespace {

// ---- helpers ------------------------------------------------------------------------------

class HString {
 public:
  HString() = default;
  explicit HString(const std::wstring& s) {
    WindowsCreateString(s.c_str(), static_cast<UINT32>(s.size()), &h_);
  }
  HString(const HString&) = delete;
  HString& operator=(const HString&) = delete;
  ~HString() {
    if (h_ != nullptr) WindowsDeleteString(h_);
  }
  HSTRING get() const { return h_; }
  HSTRING* put() {
    if (h_ != nullptr) {
      WindowsDeleteString(h_);
      h_ = nullptr;
    }
    return &h_;
  }
  std::string utf8() const {
    if (h_ == nullptr) return {};
    UINT32 len = 0;
    const wchar_t* raw = WindowsGetStringRawBuffer(h_, &len);
    return winrpa::wide_to_utf8(raw, static_cast<int>(len));
  }

 private:
  HSTRING h_ = nullptr;
};

std::string hr_text(const char* what, HRESULT hr) {
  char buf[160];
  std::snprintf(buf, sizeof(buf), "%s failed (HRESULT 0x%08lX)", what, static_cast<unsigned long>(hr));
  return buf;
}

template <typename T>
bool qi(IUnknown* from, const IID& iid, winrpa::ComPtr<T>& to) {
  return from != nullptr && SUCCEEDED(from->QueryInterface(iid, reinterpret_cast<void**>(to.put()))) && to;
}

}  // namespace

struct Word {
  std::string text;
  double x, y, w, h;
  int line;
};

struct Result {
  std::vector<Word> words;
  std::vector<std::string> lines;
  std::string language;
  double scale = 1.0;
};

// bgra: top-down 32-bit pixels of w x h. Runs on the MTA worker.
bool recognize(int w, int h, const std::vector<std::uint8_t>& bgra, double scale, int interp,
               const std::string& language, Result& out, std::string& err) {
  winrpa::ComPtr<IWICImagingFactory> wic;
  HRESULT hr = CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
                                IID_IWICImagingFactory, reinterpret_cast<void**>(wic.put()));
  if (FAILED(hr)) { err = hr_text("Creating the WIC imaging factory", hr); return false; }

  // OCR engine first: it bounds how far the image may be upscaled.
  winrpa::ComPtr<IOcrEngineStaticsAbi> statics;
  {
    HString cls(L"Windows.Media.Ocr.OcrEngine");
    hr = RoGetActivationFactory(cls.get(), kIID_IOcrEngineStatics, reinterpret_cast<void**>(statics.put()));
    if (FAILED(hr) || !statics) {
      err = hr_text("Activating Windows.Media.Ocr.OcrEngine (is this Windows 10 or later?)", hr);
      return false;
    }
  }
  winrpa::ComPtr<IInspectable> engine_insp;
  if (language.empty()) {
    hr = statics->TryCreateFromUserProfileLanguages(engine_insp.put());
  } else {
    winrpa::ComPtr<ILanguageFactoryAbi> lf;
    HString lcls(L"Windows.Globalization.Language");
    hr = RoGetActivationFactory(lcls.get(), kIID_ILanguageFactory, reinterpret_cast<void**>(lf.put()));
    if (FAILED(hr) || !lf) { err = hr_text("Activating Windows.Globalization.Language", hr); return false; }
    winrpa::ComPtr<IInspectable> lang;
    HString tag(winrpa::utf8_to_wide(language));
    hr = lf->CreateLanguage(tag.get(), lang.put());
    if (FAILED(hr) || !lang) { err = "'" + language + "' is not a valid BCP-47 language tag"; return false; }
    hr = statics->TryCreateFromLanguage(lang.get(), engine_insp.put());
  }
  if (FAILED(hr) || !engine_insp) {
    err = language.empty()
              ? "no OCR language pack matches the user's profile languages (install one under Settings > Time & language > Language)"
              : "no OCR language pack is installed for '" + language + "'";
    return false;
  }
  winrpa::ComPtr<IOcrEngineAbi> engine;
  if (!qi(engine_insp.get(), kIID_IOcrEngine, engine)) { err = "OcrEngine lacks IOcrEngine"; return false; }
  {
    winrpa::ComPtr<IInspectable> li;
    if (SUCCEEDED(engine->get_RecognizerLanguage(li.put())) && li) {
      winrpa::ComPtr<ILanguageAbi> lang;
      if (qi(li.get(), kIID_ILanguage, lang)) {
        HString tag;
        if (SUCCEEDED(lang->get_LanguageTag(tag.put()))) out.language = tag.utf8();
      }
    }
  }
  UINT32 maxdim = 0;
  if (FAILED(statics->get_MaxImageDimension(&maxdim)) || maxdim == 0U) maxdim = 2600U;
  if (scale <= 0) scale = 1.0;
  const double longest = static_cast<double>(std::max(w, h));
  if (longest * scale > maxdim) scale = static_cast<double>(maxdim) / longest;
  if (scale < 1.0 && longest <= maxdim) scale = 1.0;
  out.scale = scale;

  winrpa::ComPtr<IWICBitmap> src;
  hr = wic->CreateBitmapFromMemory(static_cast<UINT>(w), static_cast<UINT>(h), GUID_WICPixelFormat32bppBGRA,
                                   static_cast<UINT>(w) * 4U, static_cast<UINT>(bgra.size()),
                                   const_cast<BYTE*>(bgra.data()), src.put());
  if (FAILED(hr)) { err = hr_text("Wrapping the capture as a WIC bitmap", hr); return false; }

  winrpa::ComPtr<IWICBitmap> bmp;
  const UINT sw = static_cast<UINT>(std::lround(w * scale));
  const UINT sh = static_cast<UINT>(std::lround(h * scale));
  if (sw != static_cast<UINT>(w) || sh != static_cast<UINT>(h)) {
    winrpa::ComPtr<IWICBitmapScaler> scaler;
    hr = wic->CreateBitmapScaler(scaler.put());
    if (SUCCEEDED(hr)) hr = scaler->Initialize(src.get(), sw, sh, static_cast<WICBitmapInterpolationMode>(interp));
    if (SUCCEEDED(hr)) hr = wic->CreateBitmapFromSource(scaler.get(), WICBitmapCacheOnLoad, bmp.put());
    if (FAILED(hr)) { err = hr_text("Upscaling the capture", hr); return false; }
  } else {
    bmp = std::move(src);
  }

  winrpa::ComPtr<ISoftwareBitmapNativeFactoryAbi> sbf;
  hr = CoCreateInstance(kCLSID_SoftwareBitmapNativeFactory, nullptr, CLSCTX_INPROC_SERVER,
                        kIID_ISoftwareBitmapNativeFactory, reinterpret_cast<void**>(sbf.put()));
  if (FAILED(hr)) { err = hr_text("Creating the SoftwareBitmap factory (needs Windows 10 1809 or later)", hr); return false; }
  winrpa::ComPtr<IInspectable> sbmp;
  hr = sbf->CreateFromWICBitmap(bmp.get(), TRUE, kIID_ISoftwareBitmap, reinterpret_cast<void**>(sbmp.put()));
  if (FAILED(hr) || !sbmp) { err = hr_text("Converting the capture to a SoftwareBitmap", hr); return false; }

  winrpa::ComPtr<IAsyncOperationAbi> op;
  hr = engine->RecognizeAsync(sbmp.get(), op.put());
  if (FAILED(hr) || !op) { err = hr_text("OcrEngine.RecognizeAsync", hr); return false; }
  winrpa::ComPtr<IAsyncInfoAbi> info;
  if (!qi(op.get(), kIID_IAsyncInfo, info)) { err = "the OCR operation lacks IAsyncInfo"; return false; }
  int status = 0;
  const ULONGLONG deadline = GetTickCount64() + 30000ULL;
  while (SUCCEEDED(info->get_Status(&status)) && status == 0) {
    if (GetTickCount64() > deadline) {
      info->Cancel();
      err = "OCR did not finish within 30 s";
      return false;
    }
    Sleep(2);
  }
  if (status != 1) {
    HRESULT code = S_OK;
    info->get_ErrorCode(&code);
    err = hr_text("OCR recognition", code);
    return false;
  }
  winrpa::ComPtr<IInspectable> res_insp;
  hr = op->GetResults(res_insp.put());
  winrpa::ComPtr<IOcrResultAbi> res;
  if (FAILED(hr) || !qi(res_insp.get(), kIID_IOcrResult, res)) { err = hr_text("Reading the OCR result", hr); return false; }

  winrpa::ComPtr<IVectorViewAbi> lines;
  UINT32 nlines = 0;
  if (FAILED(res->get_Lines(lines.put())) || !lines || FAILED(lines->get_Size(&nlines))) {
    err = "the OCR result has no line list";
    return false;
  }
  for (UINT32 i = 0; i < nlines; ++i) {
    winrpa::ComPtr<IInspectable> li;
    winrpa::ComPtr<IOcrLineAbi> line;
    if (FAILED(lines->GetAt(i, li.put())) || !qi(li.get(), kIID_IOcrLine, line)) continue;
    HString lt;
    line->get_Text(lt.put());
    out.lines.push_back(lt.utf8());
    winrpa::ComPtr<IVectorViewAbi> words;
    UINT32 nw = 0;
    if (FAILED(line->get_Words(words.put())) || !words || FAILED(words->get_Size(&nw))) continue;
    for (UINT32 j = 0; j < nw; ++j) {
      winrpa::ComPtr<IInspectable> wi;
      winrpa::ComPtr<IOcrWordAbi> word;
      if (FAILED(words->GetAt(j, wi.put())) || !qi(wi.get(), kIID_IOcrWord, word)) continue;
      WRect r{};
      HString wt;
      word->get_BoundingRect(&r);
      word->get_Text(wt.put());
      out.words.push_back({wt.utf8(), r.X / scale, r.Y / scale, r.Width / scale, r.Height / scale,
                           static_cast<int>(i) + 1});
    }
  }
  return true;
}

// A thin region (one grid row or cell, a status bar) gets a margin in its own background colour
// before recognition. The engine returns nothing for an image under 40 pixels high, with no
// error, and it misreads or drops letters that touch the edge of the image.
const int kThinSide = 48;
const int kMargin = 16;

bool recognize_region(int w, int h, const std::vector<std::uint8_t>& bgra, double scale, int interp,
                      const std::string& language, Result& out, std::string& err) {
  if (std::min(w, h) >= kThinSide || w <= 0 || h <= 0) {
    return recognize(w, h, bgra, scale, interp, language, out, err);
  }
  auto pixel = [&](int x, int y) {
    std::uint32_t v = 0;
    std::memcpy(&v, &bgra[(static_cast<std::size_t>(y) * w + x) * 4U], 4U);
    return v | 0xFF000000U;
  };
  // Background = the commonest colour around the region's border.
  std::unordered_map<std::uint32_t, int> seen;
  std::uint32_t bg = pixel(0, 0);
  int best = 0;
  auto count = [&](std::uint32_t v) {
    const int n = ++seen[v];
    if (n > best) { best = n; bg = v; }
  };
  for (int x = 0; x < w; ++x) { count(pixel(x, 0)); count(pixel(x, h - 1)); }
  for (int y = 0; y < h; ++y) { count(pixel(0, y)); count(pixel(w - 1, y)); }

  const int pw = w + 2 * kMargin, ph = h + 2 * kMargin;
  std::vector<std::uint8_t> padded(static_cast<std::size_t>(pw) * ph * 4U);
  for (std::size_t i = 0; i < padded.size(); i += 4U) std::memcpy(&padded[i], &bg, 4U);
  for (int y = 0; y < h; ++y) {
    std::memcpy(&padded[(static_cast<std::size_t>(y + kMargin) * pw + kMargin) * 4U],
                &bgra[static_cast<std::size_t>(y) * w * 4U], static_cast<std::size_t>(w) * 4U);
  }
  if (!recognize(pw, ph, padded, scale, interp, language, out, err)) return false;
  for (Word& wd : out.words) { wd.x -= kMargin; wd.y -= kMargin; }
  return true;
}

bool load_bgra(const std::string& path, int& w, int& h, std::vector<std::uint8_t>& bgra, std::string& err) {
  winrpa::ComPtr<IWICImagingFactory> wic;
  HRESULT hr = CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
                                IID_IWICImagingFactory, reinterpret_cast<void**>(wic.put()));
  if (FAILED(hr)) { err = hr_text("Creating the WIC imaging factory", hr); return false; }
  winrpa::ComPtr<IWICBitmapDecoder> dec;
  const std::wstring wpath = winrpa::utf8_to_wide(path);
  hr = wic->CreateDecoderFromFilename(wpath.c_str(), nullptr, GENERIC_READ, WICDecodeMetadataCacheOnDemand, dec.put());
  if (FAILED(hr)) { err = "cannot decode image '" + path + "'"; return false; }
  winrpa::ComPtr<IWICBitmapFrameDecode> frame;
  winrpa::ComPtr<IWICFormatConverter> conv;
  hr = dec->GetFrame(0, frame.put());
  if (SUCCEEDED(hr)) hr = wic->CreateFormatConverter(conv.put());
  if (SUCCEEDED(hr)) hr = conv->Initialize(frame.get(), GUID_WICPixelFormat32bppBGRA, WICBitmapDitherTypeNone,
                                           nullptr, 0.0, WICBitmapPaletteTypeCustom);
  UINT uw = 0, uh = 0;
  if (SUCCEEDED(hr)) hr = conv->GetSize(&uw, &uh);
  if (FAILED(hr) || uw == 0U || uh == 0U) { err = "cannot convert image '" + path + "' to BGRA"; return false; }
  w = static_cast<int>(uw);
  h = static_cast<int>(uh);
  bgra.assign(static_cast<std::size_t>(uw) * uh * 4U, 0U);
  hr = conv->CopyPixels(nullptr, uw * 4U, static_cast<UINT>(bgra.size()), bgra.data());
  if (FAILED(hr)) { err = "cannot read pixels of '" + path + "'"; return false; }
  return true;
}

}  // namespace ocr
}  // namespace winrpa
#endif  // _WIN32

// region: integer c(x, y, width, height); width/height <= 0 means everything.
// image_path "" = the live screen (coordinates are screen pixels).
[[cpp11::register]]
cpp11::writable::list cpp_ocr(std::string image_path, cpp11::integers region, double scale,
                              std::string language, int interp) {
  using namespace cpp11::literals;
#ifdef _WIN32
  int rx = region.size() >= 4 ? region[0] : 0;
  int ry = region.size() >= 4 ? region[1] : 0;
  int rw = region.size() >= 4 ? region[2] : 0;
  int rh = region.size() >= 4 ? region[3] : 0;
  std::vector<std::uint8_t> bgra;
  std::string err;
  winrpa::ocr::Result out;
  bool ok = false;
  if (image_path.empty()) {
    if (!winrpa::img::capture_screen_bgra(rx, ry, rw, rh, bgra, err)) {
      cpp11::stop("Cannot capture the screen: %s.", err.c_str());
    }
    ok = winrpa::MtaComWorker::instance().submit([&](IUIAutomation*) {
      return winrpa::ocr::recognize_region(rw, rh, bgra, scale, interp, language, out, err);
    });
  } else {
    ok = winrpa::MtaComWorker::instance().submit([&](IUIAutomation*) {
      int w = 0, h = 0;
      std::vector<std::uint8_t> full;
      if (!winrpa::ocr::load_bgra(image_path, w, h, full, err)) return false;
      if (rw > 0 && rh > 0) {
        const int x0 = std::max(0, rx), y0 = std::max(0, ry);
        const int x1 = std::min(w, rx + rw), y1 = std::min(h, ry + rh);
        if (x1 <= x0 || y1 <= y0) { err = "the region lies outside the image"; return false; }
        bgra.resize(static_cast<std::size_t>(x1 - x0) * (y1 - y0) * 4U);
        for (int yy = y0; yy < y1; ++yy) {
          std::memcpy(&bgra[static_cast<std::size_t>(yy - y0) * (x1 - x0) * 4U],
                      &full[(static_cast<std::size_t>(yy) * w + x0) * 4U],
                      static_cast<std::size_t>(x1 - x0) * 4U);
        }
        rx = x0; ry = y0; rw = x1 - x0; rh = y1 - y0;
      } else {
        bgra.swap(full);
        rx = 0; ry = 0; rw = w; rh = h;
      }
      return winrpa::ocr::recognize_region(rw, rh, bgra, scale, interp, language, out, err);
    });
  }
  if (!ok) {
    cpp11::stop("OCR failed: %s.", err.c_str());
  }
  const R_xlen_t n = static_cast<R_xlen_t>(out.words.size());
  cpp11::writable::strings text(n);
  cpp11::writable::doubles xs(n), ys(n), ws(n), hs(n);
  cpp11::writable::integers line(n);
  for (R_xlen_t i = 0; i < n; ++i) {
    const auto& wd = out.words[static_cast<std::size_t>(i)];
    text[i] = cpp11::r_string(wd.text);
    xs[i] = wd.x + rx;
    ys[i] = wd.y + ry;
    ws[i] = wd.w;
    hs[i] = wd.h;
    line[i] = wd.line;
  }
  cpp11::writable::strings lines(static_cast<R_xlen_t>(out.lines.size()));
  for (std::size_t i = 0; i < out.lines.size(); ++i) lines[static_cast<R_xlen_t>(i)] = cpp11::r_string(out.lines[i]);
  return cpp11::writable::list({
      "text"_nm = text, "x"_nm = xs, "y"_nm = ys, "width"_nm = ws, "height"_nm = hs, "line"_nm = line,
      "lines"_nm = lines, "language"_nm = out.language, "scale"_nm = out.scale,
      "region"_nm = cpp11::writable::integers({rx, ry, rw, rh})
  });
#else
  (void)image_path;
  (void)region;
  (void)scale;
  (void)language;
  (void)interp;
  winrpa::require_windows_or_stop("rpa_ocr()");
  return cpp11::writable::list();
#endif
}

// Downsampled grayscale signature of a screen region, for "did anything
// change" checks: one value per step x step block (block mean, 0-255).
[[cpp11::register]]
cpp11::writable::list cpp_region_signature(cpp11::integers region, int step) {
  using namespace cpp11::literals;
#ifdef _WIN32
  int rx = region.size() >= 4 ? region[0] : 0;
  int ry = region.size() >= 4 ? region[1] : 0;
  int rw = region.size() >= 4 ? region[2] : 0;
  int rh = region.size() >= 4 ? region[3] : 0;
  if (step < 1) step = 1;
  std::vector<std::uint8_t> bgra;
  std::string err;
  if (!winrpa::img::capture_screen_bgra(rx, ry, rw, rh, bgra, err)) {
    cpp11::stop("Cannot capture the screen: %s.", err.c_str());
  }
  const int bw = (rw + step - 1) / step;
  const int bh = (rh + step - 1) / step;
  std::vector<double> sum(static_cast<std::size_t>(bw) * bh, 0.0);
  std::vector<int> cnt(sum.size(), 0);
  for (int y = 0; y < rh; ++y) {
    const std::uint8_t* row = &bgra[static_cast<std::size_t>(y) * rw * 4U];
    const std::size_t brow = static_cast<std::size_t>(y / step) * bw;
    for (int x = 0; x < rw; ++x) {
      const std::uint8_t* p = row + static_cast<std::size_t>(x) * 4U;
      sum[brow + x / step] += 0.114 * p[0] + 0.587 * p[1] + 0.299 * p[2];
      cnt[brow + x / step] += 1;
    }
  }
  cpp11::writable::doubles px(static_cast<R_xlen_t>(sum.size()));
  for (std::size_t i = 0; i < sum.size(); ++i) px[static_cast<R_xlen_t>(i)] = cnt[i] ? sum[i] / cnt[i] : 0.0;
  return cpp11::writable::list({"px"_nm = px, "width"_nm = bw, "height"_nm = bh,
                                "region"_nm = cpp11::writable::integers({rx, ry, rw, rh})});
#else
  (void)region;
  (void)step;
  winrpa::require_windows_or_stop("rpa_screen_signature()");
  return cpp11::writable::list();
#endif
}
