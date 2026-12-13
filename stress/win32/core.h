// What the C++ CardioSys builds share (win32/main.cpp and atl/main.cpp): the test data, the event
// log, the message boxes, and the PDF behind the shell's Save As dialog. All data is synthetic.
#pragma once
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>

#include <chrono>
#include <cstdio>
#include <ctime>
#include <fstream>
#include <map>
#include <random>
#include <sstream>
#include <string>
#include <vector>

using Rec = std::map<std::string, std::string>;
static std::vector<Rec> g_procs;
static std::mt19937 g_rng;
static double g_chaos = 0.2;
static bool g_fast = false;
static std::string g_kind = "win32";
static std::wstring g_logPath;

// ---------------------------------------------------------------- strings
static std::wstring W(const std::string& s) {
  if (s.empty()) return L"";
  int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
  std::wstring w(n, 0);
  MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), &w[0], n);
  return w;
}
static std::string U(const std::wstring& w) {
  if (w.empty()) return "";
  int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), nullptr, 0, nullptr, nullptr);
  std::string s(n, 0);
  WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), &s[0], n, nullptr, nullptr);
  return s;
}
static std::wstring GetText(HWND h) {
  int n = GetWindowTextLengthW(h);
  std::wstring s(n + 1, 0);
  GetWindowTextW(h, &s[0], n + 1);
  s.resize(n);
  return s;
}
static std::wstring Trim(std::wstring s) {
  size_t a = s.find_first_not_of(L" \t\r\n"), b = s.find_last_not_of(L" \t\r\n");
  return a == std::wstring::npos ? L"" : s.substr(a, b - a + 1);
}
static std::vector<std::string> Split(const std::string& s, char sep) {
  std::vector<std::string> out;
  std::string cur;
  std::istringstream is(s);
  while (std::getline(is, cur, sep)) out.push_back(cur);
  if (!s.empty() && s.back() == sep) out.push_back("");
  return out;
}

// ---------------------------------------------------------------- event log
static std::string JsonEsc(const std::string& s) {
  std::string o;
  for (unsigned char c : s) {
    if (c == '"' || c == '\\') { o += '\\'; o += (char)c; }
    else if (c < 0x20) { char b[8]; std::snprintf(b, sizeof b, "\\u%04x", c); o += b; }
    else o += (char)c;
  }
  return o;
}
// "kind" names this build in the log, and the log file itself.
static void OpenLog(const char* kind) {
  g_kind = kind;
  wchar_t tmp[MAX_PATH];
  GetTempPathW(MAX_PATH, tmp);
  std::wstring dir = std::wstring(tmp) + L"cardiosys";
  CreateDirectoryW(dir.c_str(), nullptr);
  g_logPath = dir + L"\\" + W(kind) + L"-events.jsonl";
}
static void LogEvent(const char* event, std::vector<std::pair<std::string, std::string>> kv = {}) {
  SYSTEMTIME st; GetSystemTime(&st);
  char ts[40];
  std::snprintf(ts, sizeof ts, "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ", st.wYear, st.wMonth, st.wDay,
                st.wHour, st.wMinute, st.wSecond, st.wMilliseconds);
  std::string line = std::string("{\"ts\":\"") + ts + "\",\"app\":\"" + g_kind + "\",\"event\":\"" + event + "\"";
  for (auto& p : kv) line += ",\"" + p.first + "\":\"" + JsonEsc(p.second) + "\"";
  line += "}\n";
  FILE* f = _wfopen(g_logPath.c_str(), L"ab");
  if (f) { fwrite(line.data(), 1, line.size(), f); fclose(f); }
}

// ---------------------------------------------------------------- dialogs
static int Ask(HWND owner, const std::wstring& text, UINT type) {
  LogEvent("dialog", {{"text", U(text)}, {"kind", "native"}});
  int r = MessageBoxW(owner, text.c_str(), L"CardioSys", type);
  const char* ans = r == IDYES ? "Yes" : r == IDNO ? "No" : r == IDOK ? "OK" : "Cancel";
  LogEvent("dialog_answer", {{"text", U(text)}, {"answer", ans}});
  return r;
}
static double Rand01() { return std::uniform_real_distribution<double>(0.0, 1.0)(g_rng); }
static void MaybeSessionWarning(HWND owner) {
  if (g_chaos > 0 && Rand01() < g_chaos) Ask(owner, L"Session will expire in 5 minutes.", MB_OK | MB_ICONINFORMATION);
}

// ---------------------------------------------------------------- data
// Walks up from the exe, so that a build folder inside stress/ finds the test files.
static std::wstring FindUp(const std::wstring& rel) {
  wchar_t buf[MAX_PATH];
  GetModuleFileNameW(nullptr, buf, MAX_PATH);
  std::wstring dir(buf);
  for (int i = 0; i < 6; i++) {
    size_t p = dir.find_last_of(L"\\/");
    if (p == std::wstring::npos) break;
    dir = dir.substr(0, p);
    for (const wchar_t* sub : {L"\\", L"\\stress\\"}) {
      std::wstring cand = dir + sub + rel;
      if (GetFileAttributesW(cand.c_str()) != INVALID_FILE_ATTRIBUTES) return cand;
    }
  }
  return L"";
}
static std::wstring FindData() { return FindUp(L"data\\procedures.csv"); }
static bool LoadProcedures(const std::wstring& path) {
  FILE* f = _wfopen(path.c_str(), L"rb");
  if (!f) return false;
  std::string all;
  char buf[4096];
  size_t n;
  while ((n = fread(buf, 1, sizeof buf, f)) > 0) all.append(buf, n);
  fclose(f);
  std::istringstream is(all);
  std::string line;
  std::vector<std::string> head;
  while (std::getline(is, line)) {
    if (!line.empty() && line.back() == '\r') line.pop_back();
    if (line.empty()) continue;
    auto cells = Split(line, ',');
    if (head.empty()) { head = cells; continue; }
    Rec r;
    for (size_t i = 0; i < head.size(); i++) r[head[i]] = i < cells.size() ? cells[i] : "";
    g_procs.push_back(r);
  }
  return !g_procs.empty();
}
static int FindProc(const std::wstring& q) {
  std::string key = U(Trim(q));
  for (auto& c : key) c = (char)toupper((unsigned char)c);
  for (size_t i = 0; i < g_procs.size(); i++)
    if (g_procs[i]["proc_no"] == key) return (int)i;
  return -1;
}

// ---------------------------------------------------------------- PDF
static std::string PdfEsc(const std::string& s) {
  std::string o;
  for (unsigned char c : s) {
    if (c < 0x20 || c > 0x7e) o += '?';
    else { if (c == '(' || c == ')' || c == '\\') o += '\\'; o += (char)c; }
  }
  return o;
}
static std::string MakePdf(Rec& r) {
  std::string meds = r["medications"];
  for (size_t p; (p = meds.find(';')) != std::string::npos;) meds.replace(p, 1, ", ");
  std::vector<std::string> lines = {
      "CardioSys - Cardiac Catheterisation Report",
      "SYNTHETIC TEST DATA - NOT A REAL PATIENT",
      "",
      "Procedure no: " + r["proc_no"],
      "Patient: " + r["patient_name"] + "   MRN: " + r["mrn"] + "   DOB: " + r["dob"] + "   Sex: " + r["sex"],
      "Procedure: " + r["procedure"] + "   Date: " + r["proc_date"],
      "Cardiologist: " + r["cardiologist"],
      "",
      "LVEF: " + r["lvef"] + "%   Aortic pressure: " + r["ao_pressure"] + " mmHg",
      "LVEDP: " + r["lv_edp"] + " mmHg   Cardiac output: " + r["cardiac_output"] + " L/min",
      "Medications: " + meds,
      "",
      r["signed"] == "Y" ? "Report status: signed" : "Report status: DRAFT (unsigned)"};
  std::string content = "BT /F1 11 Tf 50 790 Td 16 TL\n";
  for (auto& l : lines) content += "(" + PdfEsc(l) + ") Tj T*\n";
  content += "ET\n";
  std::vector<std::string> objs = {
      "<< /Type /Catalog /Pages 2 0 R >>",
      "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
      "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
      "<< /Length " + std::to_string(content.size()) + " >>\nstream\n" + content + "endstream"};
  std::string out = "%PDF-1.4\n";
  std::vector<size_t> offs;
  for (size_t i = 0; i < objs.size(); i++) {
    offs.push_back(out.size());
    out += std::to_string(i + 1) + " 0 obj\n" + objs[i] + "\nendobj\n";
  }
  size_t xref = out.size();
  out += "xref\n0 " + std::to_string(objs.size() + 1) + "\n0000000000 65535 f \n";
  for (size_t o : offs) { char b[24]; std::snprintf(b, sizeof b, "%010zu 00000 n \n", o); out += b; }
  out += "trailer\n<< /Size " + std::to_string(objs.size() + 1) + " /Root 1 0 R >>\nstartxref\n" +
         std::to_string(xref) + "\n%%EOF\n";
  return out;
}

// The shell's Save As dialog. Returns the path written, or "" when it was cancelled.
static std::wstring SaveReport(HWND owner, Rec& r) {
  std::wstring saved;
  std::wstring name = W(r["proc_no"]) + L"_cath_report.pdf";
  IFileSaveDialog* dlg = nullptr;
  if (FAILED(CoCreateInstance(CLSID_FileSaveDialog, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dlg)))) return saved;
  COMDLG_FILTERSPEC spec[] = {{L"PDF files (*.pdf)", L"*.pdf"}};
  dlg->SetFileTypes(1, spec);
  dlg->SetDefaultExtension(L"pdf");
  dlg->SetTitle(L"Save report as");
  dlg->SetFileName(name.c_str());
  PWSTR docs = nullptr;
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Documents, 0, nullptr, &docs))) {
    IShellItem* folder = nullptr;
    if (SUCCEEDED(SHCreateItemFromParsingName(docs, nullptr, IID_PPV_ARGS(&folder)))) {
      dlg->SetFolder(folder);
      folder->Release();
    }
    CoTaskMemFree(docs);
  }
  if (SUCCEEDED(dlg->Show(owner))) {
    IShellItem* item = nullptr;
    if (SUCCEEDED(dlg->GetResult(&item))) {
      PWSTR path = nullptr;
      if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &path))) {
        std::string pdf = MakePdf(r);
        FILE* f = _wfopen(path, L"wb");
        if (f) {
          fwrite(pdf.data(), 1, pdf.size(), f);
          fclose(f);
          saved = path;
          LogEvent("saved", {{"proc_no", r["proc_no"]}, {"path", U(path)}, {"bytes", std::to_string(pdf.size())}});
        } else {
          Ask(owner, L"Could not write " + std::wstring(path) + L".", MB_OK | MB_ICONERROR);
        }
        CoTaskMemFree(path);
      }
      item->Release();
    }
  } else {
    LogEvent("save_cancel", {{"proc_no", r["proc_no"]}});
  }
  dlg->Release();
  return saved;
}
