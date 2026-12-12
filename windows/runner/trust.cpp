#include <windows.h>
#include <aclapi.h>
#include <shellapi.h>
#include <sddl.h>
#include <shlobj.h>
#include <softpub.h>
#include <wintrust.h>
#include <filesystem>
#include <fstream>
#include <string>
#if defined(KAZENLO_DEV_TRUST) && !defined(_DEBUG)
#error Development trust is restricted to Debug builds
#endif
extern "C" __declspec(dllexport) int KazenloDevMode() {
#ifdef KAZENLO_DEV_TRUST
  return 1;
#else
  return 0;
#endif
}
extern "C" __declspec(dllexport) int KazenloPortableTest() {
#ifdef KAZENLO_PORTABLE_TEST
  return 1;
#else
  return 0;
#endif
}
bool readOnlyMode = false;
static bool accountChanged = false;
extern "C" __declspec(dllexport) int KazenloAccountChanged() {
  return accountChanged ? 1 : 0;
}
#ifdef KAZENLO_DEV_TRUST
extern "C" __declspec(dllexport) const wchar_t* KazenloDevBanner() {
  return L"DEV TRUST — 未校验来源";
}
bool prepare_trusted_runtime() {
  wchar_t exe[32768];
  DWORD n=GetModuleFileNameW(nullptr,exe,ARRAYSIZE(exe));
  if (!n || n==ARRAYSIZE(exe)) return false;
  auto dir=std::filesystem::path(exe).parent_path();
  std::error_code ec;
  for (auto name : {L"AvenRoute.exe",L"wintun.dll",L"kazenlo_native.dll"}) {
    if (!std::filesystem::is_regular_file(dir / name,ec) || ec) return false;
  }
  OutputDebugStringW(L"DEV TRUST — 未校验来源\n");
  return true;
}
#else
#include "trust_pins.h"

namespace {
using Path = std::filesystem::path;
Path app;

std::wstring hex(const BYTE* bytes, DWORD size) {
  std::wstring result;
  for (DWORD i = 0; i < size; ++i) {
    constexpr wchar_t digits[] = L"0123456789ABCDEF";
    result += digits[bytes[i] >> 4];
    result += digits[bytes[i] & 15];
  }
  return result;
}

#ifndef KAZENLO_PORTABLE_TEST
Path kernel;
bool signed_by_publisher(const Path& file) {
  WINTRUST_FILE_INFO info{};
  info.cbStruct = sizeof(info);
  info.pcwszFilePath = file.c_str();
  WINTRUST_DATA data{};
  data.cbStruct = sizeof(data);
  data.dwUIChoice = WTD_UI_NONE;
  data.dwUnionChoice = WTD_CHOICE_FILE;
  data.pFile = &info;
  data.dwStateAction = WTD_STATEACTION_VERIFY;
  GUID policy = WINTRUST_ACTION_GENERIC_VERIFY_V2;
  bool valid = false;
  if (WinVerifyTrust(nullptr, &policy, &data) == ERROR_SUCCESS) {
    auto provider = WTHelperProvDataFromStateData(data.hWVTStateData);
    auto signer = provider ? WTHelperGetProvSignerFromChain(provider, 0, FALSE, 0) : nullptr;
    if (signer && signer->csCertChain) {
      BYTE hash[32];
      DWORD length = sizeof(hash);
      valid = CertGetCertificateContextProperty(signer->pasCertChain[0].pCert,
          CERT_SHA256_HASH_PROP_ID, hash, &length) && hex(hash, length) == kPublisher;
    }
  }
  data.dwStateAction = WTD_STATEACTION_CLOSE;
  WinVerifyTrust(nullptr, &policy, &data);
  return valid;
}

#endif
bool matches(const Path& path, const wchar_t* digest, bool pe = true) {
  std::ifstream input(path, std::ios::binary);
  if (!input) return false;
  if (pe) {
    IMAGE_DOS_HEADER dos{};
    IMAGE_NT_HEADERS64 nt{};
    input.read(reinterpret_cast<char*>(&dos), sizeof(dos));
    if (!input || dos.e_magic != IMAGE_DOS_SIGNATURE || dos.e_lfanew < 0) return false;
    input.seekg(dos.e_lfanew);
    input.read(reinterpret_cast<char*>(&nt), sizeof(nt));
    if (!input || nt.Signature != IMAGE_NT_SIGNATURE ||
        nt.FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64 ||
        nt.OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return false;
    input.seekg(0);
  }
  if (!digest) return pe;
  HCRYPTPROV provider{};
  HCRYPTHASH hash{};
  if (!CryptAcquireContextW(&provider, nullptr, nullptr, PROV_RSA_AES, CRYPT_VERIFYCONTEXT)) return false;
  bool ok = CryptCreateHash(provider, CALG_SHA_256, 0, 0, &hash) != FALSE;
  BYTE buffer[16384];
  while (ok && input) {
    input.read(reinterpret_cast<char*>(buffer), sizeof(buffer));
    ok = CryptHashData(hash, buffer, static_cast<DWORD>(input.gcount()), 0) != FALSE;
  }
  BYTE result[32];
  DWORD length = sizeof(result);
  ok = ok && input.eof() && CryptGetHashParam(hash, HP_HASHVAL, result, &length, 0)
      && hex(result, length) == digest;
  if (hash) CryptDestroyHash(hash);
  CryptReleaseContext(provider, 0);
  return ok;
}

#ifdef KAZENLO_PORTABLE_TEST
}  // namespace

extern "C" __declspec(dllexport) const wchar_t* KazenloVerifyKernel() {
  return matches(app / L"kernel-manifest.json", kManifest, false) &&
         matches(app / L"kazenlo_native.dll", kNative) &&
         matches(app / L"AvenRoute.exe", kCore) ? app.c_str() : nullptr;
}

bool prepare_trusted_runtime() {
  HANDLE token;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return false;
  TOKEN_ELEVATION elevation{};
  DWORD length = 0;
  BOOL ok = GetTokenInformation(token, TokenElevation, &elevation, sizeof(elevation), &length);
  CloseHandle(token);
  if (!ok || elevation.TokenIsElevated) return false;
  wchar_t path[32768];
  DWORD size = GetModuleFileNameW(nullptr, path, ARRAYSIZE(path));
  if (!size || size == ARRAYSIZE(path)) return false;
  app = Path(path).parent_path();
  return KazenloVerifyKernel() != nullptr;
}
#else
bool trusted_sid(PSID sid) {
  if (IsWellKnownSid(sid, WinLocalSystemSid) || IsWellKnownSid(sid, WinBuiltinAdministratorsSid)) return true;
  LPWSTR text = nullptr;
  if (!ConvertSidToStringSidW(sid, &text)) return false;
  bool installer = std::wstring(text) == L"S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464";
  LocalFree(text);
  return installer;
}

bool protected_path(const Path& path) {
  if (GetFileAttributesW(path.c_str()) & FILE_ATTRIBUTE_REPARSE_POINT) return false;
  PSID owner = nullptr;
  PACL acl = nullptr;
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  if (GetNamedSecurityInfoW(path.c_str(), SE_FILE_OBJECT,
      OWNER_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION, &owner, nullptr,
      &acl, nullptr, &descriptor) != ERROR_SUCCESS) return false;
  bool safe = owner && trusted_sid(owner) && acl;
  for (DWORD i = 0; safe && i < acl->AceCount; ++i) {
    void* raw = nullptr;
    if (!GetAce(acl, i, &raw)) { safe = false; break; }
    auto entry = static_cast<ACCESS_ALLOWED_ACE*>(raw);
    if (entry->Header.AceFlags & INHERIT_ONLY_ACE) continue;
    if (entry->Header.AceType == ACCESS_DENIED_ACE_TYPE) continue;
    if (entry->Header.AceType != ACCESS_ALLOWED_ACE_TYPE) { safe = false; break; }
    constexpr DWORD write = DELETE | WRITE_DAC | WRITE_OWNER | GENERIC_ALL |
        GENERIC_WRITE | FILE_DELETE_CHILD | FILE_WRITE_DATA | FILE_APPEND_DATA |
        FILE_WRITE_ATTRIBUTES | FILE_WRITE_EA;
    if ((entry->Mask & write) && !trusted_sid(&entry->SidStart)) safe = false;
  }
  LocalFree(descriptor);
  return safe;
}

bool ensure_directory(const Path& dir) {
  PSECURITY_DESCRIPTOR sd = nullptr;
  if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(
      L"O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;GRGX;;;BU)",
      SDDL_REVISION_1, &sd, nullptr)) return false;
  SECURITY_ATTRIBUTES attr{sizeof(SECURITY_ATTRIBUTES), sd, FALSE};
  bool created = CreateDirectoryW(dir.c_str(), &attr) || GetLastError() == ERROR_ALREADY_EXISTS;
  LocalFree(sd);
  return created && protected_path(dir);
}

bool exact_name(const Path& dir, const wchar_t* expected) {
  std::error_code ec;
  std::filesystem::directory_iterator it(dir, ec), end;
  int matches_found = 0;
  for (; !ec && it != end; it.increment(ec)) {
    auto actual = it->path().filename().wstring();
    if (_wcsicmp(actual.c_str(), expected) == 0) {
      if (actual != expected) return false;
      ++matches_found;
    }
  }
  return !ec && matches_found == 1;
}

bool verify_integrity(const Path& dir, const wchar_t* name=L"AvenRoute.exe") {
  auto exe=dir/name;
  auto dll=dir/L"wintun.dll";
  return protected_path(dir) && exact_name(dir,name) && protected_path(exe) &&
      protected_path(dll) && matches(dll,kDriver) && matches(exe,nullptr) &&
      signed_by_publisher(exe);
}

bool matches_pin(const Path& dir,const wchar_t* digest=kCore) {
  return matches(dir/L"AvenRoute.exe",digest,false);
}

bool verify(const Path& dir,const wchar_t* digest=kCore) {
  return verify_integrity(dir) && matches_pin(dir,digest);
}

bool check_app() {
  auto native = app / L"kazenlo_native.dll";
  return protected_path(app) && protected_path(native) &&
      matches(app / L"kernel-manifest.json", kManifest, false) &&
      matches(native, kNative) && signed_by_publisher(native) &&
      signed_by_publisher(app / L"Kazenlo.exe");
}
}  // namespace

extern "C" __declspec(dllexport) const wchar_t* KazenloVerifyKernel() {
  return check_app() && protected_path(kernel.parent_path()) &&
      matches(kernel.parent_path() / L"kernel-manifest.json", kManifest, false) && verify(kernel)
      ? kernel.c_str() : nullptr;
}

extern "C" __declspec(dllexport) const wchar_t* KazenloUserSid() {
  static std::wstring sid;
  HANDLE token;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return nullptr;
  DWORD length = 0;
  alignas(TOKEN_USER) BYTE buffer[sizeof(TOKEN_USER) + SECURITY_MAX_SID_SIZE];
  BOOL ok = GetTokenInformation(token, TokenUser, buffer, sizeof(buffer), &length);
  CloseHandle(token);
  LPWSTR text = nullptr;
  if (!ok || !ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER*>(buffer)->User.Sid, &text))
    return nullptr;
  sid = text;
  LocalFree(text);
  return sid.c_str();
}

extern "C" __declspec(dllexport) int KazenloVerifyUpdate(const wchar_t* version) {
  if (!version || !KazenloVerifyKernel()) return 0;
  if (!*version || *version==L'.' || wcsspn(version,L"0123456789.")!=wcslen(version) ||
      wcsstr(version,L"..") || version[wcslen(version)-1]==L'.') return 0;
  auto slot=kernel/version;
  if (!protected_path(slot)) return 0;
  auto driver=slot/L"wintun.dll";
  if (!CopyFileW((kernel/L"wintun.dll").c_str(),driver.c_str(),TRUE)
      && GetLastError()!=ERROR_FILE_EXISTS) return 0;
  if (!verify_integrity(slot)) return 0;
  auto receipt=slot/L"update.json";
  std::error_code ec;
  if (std::filesystem::exists(receipt,ec)) {
    if (!protected_path(receipt)) return 0;
    auto library=LoadLibraryExW((app/L"kazenlo_native.dll").c_str(),nullptr,
        LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!library) return 0;
    using Check=int(__cdecl*)(const wchar_t*,size_t);
    auto proc=GetProcAddress(library,"kazenlo_signed_slot");
    Check check=nullptr;
    static_assert(sizeof(proc)==sizeof(check));
    memcpy(&check,&proc,sizeof(check));
    int result=check ? check(slot.c_str(),slot.native().size()) : 0;
    FreeLibrary(library);
    return result;
  }
  if (ec) return 0;
  for (auto pin:kUpdates) {
    if (pin.version && !wcscmp(pin.version,version)) return matches_pin(slot,pin.digest);
  }
  return 0;
}

bool prepare_trusted_runtime() {
  wchar_t path[32768];
  DWORD size = GetModuleFileNameW(nullptr, path, ARRAYSIZE(path));
  if (!size || size == ARRAYSIZE(path)) return false;
  app = Path(path).parent_path();
  HANDLE token;
  TOKEN_ELEVATION elevation{};
  DWORD length=0;
  if (!OpenProcessToken(GetCurrentProcess(),TOKEN_QUERY,&token)) return false;
  BOOL ok=GetTokenInformation(token,TokenElevation,&elevation,sizeof(elevation),&length);
  CloseHandle(token);
  if (!ok) return false;
  if (FAILED(SHGetFolderPathW(nullptr, CSIDL_PROGRAM_FILES, nullptr, 0, path))) return false;
  if (app.parent_path() != Path(path) || !protected_path(app)) {
    if (elevation.TokenIsElevated) return false;
    readOnlyMode=true;
    return true;
  }
  if (FAILED(SHGetFolderPathW(nullptr, CSIDL_COMMON_APPDATA, nullptr, 0, path))) return false;
  kernel = Path(path) / L"Kazenlo" / L"bin";
#ifdef _DEBUG
  DWORD count = GetEnvironmentVariableW(L"KAZENLO_PROTECTED_DIR", path, ARRAYSIZE(path));
  if (count >= ARRAYSIZE(path)) return false;
  if (count) {
    if (!Path(path).is_absolute()) return false;
    kernel = Path(path) / L"bin";
  }
#endif
  if (!check_app() || !verify(app)) return false;
  std::error_code ec;
  // Include Flutter's AOT data, static DLL dependencies and nested directories.
  std::filesystem::recursive_directory_iterator it(app, ec), end;
  for (; !ec && it != end; it.increment(ec)) {
    if (!protected_path(it->path())) return false;
  }
  if (ec) return false;
  bool installed = std::filesystem::exists(kernel, ec);
  if (ec || (installed && (!protected_path(kernel.parent_path()) || !protected_path(kernel)))) return false;
  if (ec || (std::filesystem::exists(kernel.parent_path(),ec) && !protected_path(kernel.parent_path())) || ec) return false;
  const bool legacy = installed && exact_name(kernel, L"avenroute.exe");
  const auto old = kernel / (legacy ? L"avenroute.exe" : L"AvenRoute.exe");
  const auto backup = kernel / L"AvenRoute.exe.legacy";
  const auto manifest = kernel.parent_path() / L"kernel-manifest.json";
  const auto saved = kernel.parent_path() / L"kernel-manifest.previous";
  const bool present = std::filesystem::exists(old,ec);
  if (ec) return false;
  const bool hadManifest = std::filesystem::exists(manifest,ec);
  if (ec || (hadManifest && !protected_path(manifest))) return false;
  if (installed && (std::filesystem::exists(backup,ec) || ec ||
                    std::filesystem::exists(saved,ec) || ec)) return false;
  if (present && !verify_integrity(kernel,legacy ? L"avenroute.exe" : L"AvenRoute.exe")) return false;
  const bool replace = !present || legacy || !matches_pin(kernel);
  if (!replace && (!hadManifest || !matches(manifest,kManifest,false))) return false;
  const wchar_t* sid=KazenloUserSid();
  if (!sid) return false;
  if (!elevation.TokenIsElevated) {
    // UAC may rebuild the environment for another user. Carry the display hint
    // as an argument too. Neither value grants any privilege.
    SetEnvironmentVariableW(L"KAZENLO_LAUNCH_SID",sid);
    std::wstring hint=std::wstring(L"--launch-sid=")+sid;
    auto result=ShellExecuteW(nullptr,L"runas",(app / L"Kazenlo.exe").c_str(),hint.c_str(),app.c_str(),SW_SHOW);
    DWORD error=GetLastError();
    if (reinterpret_cast<INT_PTR>(result)<=32) {
      if (error != ERROR_CANCELLED) return false;
      readOnlyMode=true;
      return true;
    }
    ExitProcess(0);
  }
  wchar_t from[256]{};
  DWORD len=GetEnvironmentVariableW(L"KAZENLO_LAUNCH_SID",from,ARRAYSIZE(from));
  std::wstring origin=len && len<ARRAYSIZE(from) ? from : L"";
  int argc=0;
  LPWSTR* argv=CommandLineToArgvW(GetCommandLineW(),&argc);
  if (!argv) return false;
  for (int i=1;i<argc;++i) {
    std::wstring arg(argv[i]);
    if (arg.rfind(L"--launch-sid=",0)==0) origin=arg.substr(13);
  }
  LocalFree(argv);
  accountChanged=!origin.empty() && origin!=sid;
  SetEnvironmentVariableW(L"KAZENLO_LAUNCH_SID",nullptr);
  if (replace) {
    if (!ensure_directory(kernel.parent_path()) || !ensure_directory(kernel) ||
        !verify(app) || !check_app()) return false;
    const auto driver=kernel/L"wintun.dll";
    if (!std::filesystem::exists(driver,ec) &&
        (ec || !CopyFileW((app/L"wintun.dll").c_str(),driver.c_str(),TRUE))) return false;
    if (!protected_path(driver) || !matches(driver,kDriver)) return false;
    if (present && !MoveFileW(old.c_str(),backup.c_str())) return false;
    if (hadManifest && !MoveFileW(manifest.c_str(),saved.c_str())) {
      if (present) MoveFileW(backup.c_str(),old.c_str());
      return false;
    }
    auto current=kernel/L"AvenRoute.exe";
    bool copied=CopyFileW((app/L"AvenRoute.exe").c_str(),current.c_str(),TRUE)!=FALSE;
    bool wrote=copied && CopyFileW((app/L"kernel-manifest.json").c_str(),manifest.c_str(),TRUE);
    if (!wrote || !KazenloVerifyKernel()) {
      if (wrote) DeleteFileW(manifest.c_str());
      if (copied) DeleteFileW(current.c_str());
      if (present) MoveFileW(backup.c_str(),old.c_str());
      if (hadManifest) MoveFileW(saved.c_str(),manifest.c_str());
      return false;
    }
    if (present && !DeleteFileW(backup.c_str())) return false;
    if (hadManifest && !DeleteFileW(saved.c_str())) return false;
  }
  return KazenloVerifyKernel() != nullptr;
}

#endif

#endif
