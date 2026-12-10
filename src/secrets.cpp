// Windows Credential Manager access for rpa_secret() / rpa_secret_set().
//
// Generic credentials only (CRED_TYPE_GENERIC), the kind created by
// `cmdkey /generic:NAME /user:USER /pass` or the Credential Manager control
// panel. Secret bytes are wiped from native buffers before returning.

#include <cpp11.hpp>

#include <cstring>
#include <string>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#include <wincred.h>

namespace {

std::wstring secrets_utf8_to_wide(const std::string& s) {
  if (s.empty()) {
    return std::wstring();
  }
  const int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
  if (n <= 0) {
    cpp11::stop("Invalid UTF-8 text.");
  }
  std::wstring w(static_cast<size_t>(n), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), &w[0], n);
  return w;
}

std::string secrets_wide_to_utf8(const wchar_t* w, int len) {
  if (len <= 0) {
    return std::string();
  }
  const int n = WideCharToMultiByte(CP_UTF8, 0, w, len, nullptr, 0, nullptr, nullptr);
  if (n <= 0) {
    return std::string();
  }
  std::string out(static_cast<size_t>(n), '\0');
  WideCharToMultiByte(CP_UTF8, 0, w, len, &out[0], n, nullptr, nullptr);
  return out;
}

bool secrets_valid_utf8(const unsigned char* p, size_t n) {
  return n == 0 ||
         MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, reinterpret_cast<const char*>(p),
                             static_cast<int>(n), nullptr, 0) > 0;
}

// cmdkey and the control panel store the password as UTF-16LE; some tools
// store raw UTF-8 bytes. Odd-sized blobs, and even-sized ones without any NUL
// byte that are valid UTF-8, are treated as UTF-8.
std::string secrets_decode_blob(const unsigned char* p, size_t n) {
  if (n == 0) {
    return std::string();
  }
  bool utf16 = (n % 2 == 0);
  if (utf16) {
    bool has_nul = false;
    for (size_t i = 0; i < n; ++i) {
      if (p[i] == 0) {
        has_nul = true;
        break;
      }
    }
    if (!has_nul && secrets_valid_utf8(p, n)) {
      utf16 = false;
    }
  }
  if (utf16) {
    std::vector<wchar_t> w(n / 2);
    memcpy(w.data(), p, n);
    int len = static_cast<int>(w.size());
    while (len > 0 && w[static_cast<size_t>(len) - 1] == L'\0') {
      --len;
    }
    std::string out = secrets_wide_to_utf8(w.data(), len);
    SecureZeroMemory(w.data(), w.size() * sizeof(wchar_t));
    return out;
  }
  size_t len = n;
  while (len > 0 && p[len - 1] == 0) {
    --len;
  }
  return std::string(reinterpret_cast<const char*>(p), len);
}

}  // namespace
#endif

[[cpp11::register]]
cpp11::sexp cpp_cred_read(std::string target) {
#ifdef _WIN32
  const std::wstring wt = secrets_utf8_to_wide(target);
  PCREDENTIALW cred = nullptr;
  if (!CredReadW(wt.c_str(), CRED_TYPE_GENERIC, 0, &cred)) {
    const DWORD err = GetLastError();
    if (err == ERROR_NOT_FOUND || err == ERROR_NO_SUCH_LOGON_SESSION) {
      return R_NilValue;
    }
    cpp11::stop("CredReadW failed (Windows error %lu).", static_cast<unsigned long>(err));
  }
  std::string secret = secrets_decode_blob(cred->CredentialBlob, cred->CredentialBlobSize);
  std::string user;
  if (cred->UserName != nullptr) {
    user = secrets_wide_to_utf8(cred->UserName, static_cast<int>(wcslen(cred->UserName)));
  }
  if (cred->CredentialBlob != nullptr && cred->CredentialBlobSize > 0) {
    SecureZeroMemory(cred->CredentialBlob, cred->CredentialBlobSize);
  }
  CredFree(cred);

  cpp11::writable::list out({cpp11::as_sexp(secret), cpp11::as_sexp(user)});
  out.names() = {"secret", "user"};
  if (!secret.empty()) {
    SecureZeroMemory(&secret[0], secret.size());
  }
  return out;
#else
  (void)target;
  return R_NilValue;
#endif
}

[[cpp11::register]]
bool cpp_cred_write(std::string target, std::string user, std::string secret, bool session_only) {
#ifdef _WIN32
  const std::wstring wt = secrets_utf8_to_wide(target);
  const std::wstring wu = secrets_utf8_to_wide(user);
  std::wstring ws = secrets_utf8_to_wide(secret);
  if (!secret.empty()) {
    SecureZeroMemory(&secret[0], secret.size());
  }
  if (ws.size() * sizeof(wchar_t) > CRED_MAX_CREDENTIAL_BLOB_SIZE) {
    SecureZeroMemory(&ws[0], ws.size() * sizeof(wchar_t));
    cpp11::stop("Secret is too long for Windows Credential Manager.");
  }

  CREDENTIALW cred = {};
  cred.Type = CRED_TYPE_GENERIC;
  cred.TargetName = const_cast<LPWSTR>(wt.c_str());
  cred.UserName = wu.empty() ? nullptr : const_cast<LPWSTR>(wu.c_str());
  cred.CredentialBlobSize = static_cast<DWORD>(ws.size() * sizeof(wchar_t));
  cred.CredentialBlob = ws.empty() ? nullptr : reinterpret_cast<LPBYTE>(&ws[0]);
  cred.Persist = session_only ? CRED_PERSIST_SESSION : CRED_PERSIST_LOCAL_MACHINE;

  const BOOL ok = CredWriteW(&cred, 0);
  const DWORD err = ok ? 0 : GetLastError();
  if (!ws.empty()) {
    SecureZeroMemory(&ws[0], ws.size() * sizeof(wchar_t));
  }
  if (!ok) {
    cpp11::stop("CredWriteW failed (Windows error %lu).", static_cast<unsigned long>(err));
  }
  return true;
#else
  (void)target;
  (void)user;
  (void)secret;
  (void)session_only;
  cpp11::stop("Windows Credential Manager is only available on Windows.");
  return false;
#endif
}

[[cpp11::register]]
bool cpp_cred_delete(std::string target) {
#ifdef _WIN32
  const std::wstring wt = secrets_utf8_to_wide(target);
  if (!CredDeleteW(wt.c_str(), CRED_TYPE_GENERIC, 0)) {
    const DWORD err = GetLastError();
    if (err == ERROR_NOT_FOUND) {
      return false;
    }
    cpp11::stop("CredDeleteW failed (Windows error %lu).", static_cast<unsigned long>(err));
  }
  return true;
#else
  (void)target;
  return false;
#endif
}
