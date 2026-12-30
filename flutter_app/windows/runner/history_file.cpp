// Owned, local activity history. Inspect and read the same opened file.
#include <windows.h>
#include <aclapi.h>
#include <sddl.h>
#include <cstring>
#include <cstdint>
#include <memory>
#include <vector>
#include <string>

namespace {
bool LocalPath(const wchar_t* path) {
  if (!path) return false;
  const std::wstring name(path);
  if (name.size() < 3 || name[1] != L':' || name[2] != L'\\' ||
      name.find(L':', 2) != std::wstring::npos) return false;
  const UINT drive = GetDriveTypeW(name.substr(0, 3).c_str());
  return drive == DRIVE_FIXED || drive == DRIVE_REMOVABLE || drive == DRIVE_RAMDISK;
}

struct PinnedDirectories {
  std::vector<HANDLE> handles;
  ~PinnedDirectories() {
    for (HANDLE handle : handles) CloseHandle(handle);
  }
};

bool OwnedByUser(HANDLE file) {
  PSID owner = nullptr;
  PSECURITY_DESCRIPTOR sd = nullptr;
  if (GetSecurityInfo(file, SE_FILE_OBJECT, OWNER_SECURITY_INFORMATION,
                      &owner, nullptr, nullptr, nullptr, &sd) != ERROR_SUCCESS)
    return false;
  HANDLE token = nullptr;
  bool owned = false;
  if (OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
    DWORD size = 0;
    GetTokenInformation(token, TokenUser, nullptr, 0, &size);
    std::vector<BYTE> data(size);
    if (size && GetTokenInformation(token, TokenUser, data.data(), size, &size))
      owned = EqualSid(owner, reinterpret_cast<TOKEN_USER*>(data.data())->User.Sid) != FALSE;
    CloseHandle(token);
  }
  LocalFree(sd);
  return owned;
}
}

// Model weights can belong to a service. Pin existing local directories
// without creating any, and never follow a reparse point to another host.
extern "C" __declspec(dllexport) HANDLE maprisma_gguf_open(
    const wchar_t* path, int64_t* size) {
  if (!size || !LocalPath(path)) return nullptr;
  const std::wstring name(path);
  PinnedDirectories parents;
  for (size_t end = name.find(L'\\', 3); end != std::wstring::npos;
       end = name.find(L'\\', end + 1)) {
    HANDLE dir = CreateFileW(name.substr(0, end).c_str(), FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING,
        FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (dir == INVALID_HANDLE_VALUE) return nullptr;
    parents.handles.push_back(dir);
    BY_HANDLE_FILE_INFORMATION part{};
    if (!GetFileInformationByHandle(dir, &part) ||
        !(part.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ||
        (part.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) return nullptr;
  }
  HANDLE file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE,
      nullptr, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_RANDOM_ACCESS, nullptr);
  if (file == INVALID_HANDLE_VALUE) return nullptr;
  BY_HANDLE_FILE_INFORMATION info{};
  LARGE_INTEGER length{};
  if (GetFileType(file) != FILE_TYPE_DISK || !GetFileInformationByHandle(file, &info) ||
      (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) ||
      !GetFileSizeEx(file, &length)) {
    CloseHandle(file);
    return nullptr;
  }
  *size = length.QuadPart;
  return file;
}

// Metadata fields: attributes, volume, file ID, size, creation, modification, change.
// Timestamps are in Windows FILETIME units.
extern "C" __declspec(dllexport) HANDLE maprisma_history_open(
    const wchar_t* path, BOOL read_data, int64_t* meta) {
  if (!LocalPath(path) || !meta) return nullptr;
  HANDLE h = CreateFileW(path, READ_CONTROL | FILE_READ_ATTRIBUTES |
                               (read_data ? GENERIC_READ : 0),
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
      OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (h == INVALID_HANDLE_VALUE) {
    meta[0] = -static_cast<int64_t>(GetLastError());
    return nullptr;
  }
  BY_HANDLE_FILE_INFORMATION info{};
  FILE_BASIC_INFO times{};
  if (GetFileType(h) != FILE_TYPE_DISK || !GetFileInformationByHandle(h, &info) ||
      (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) ||
      (read_data && (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) ||
      !GetFileInformationByHandleEx(h, FileBasicInfo, &times, sizeof(times)) || !OwnedByUser(h)) {
    CloseHandle(h);
    return nullptr;
  }
  meta[0] = info.dwFileAttributes;
  meta[1] = info.dwVolumeSerialNumber;
  meta[2] = (static_cast<uint64_t>(info.nFileIndexHigh) << 32) | info.nFileIndexLow;
  meta[3] = (static_cast<uint64_t>(info.nFileSizeHigh) << 32) | info.nFileSizeLow;
  meta[4] = times.CreationTime.QuadPart;
  meta[5] = times.LastWriteTime.QuadPart;
  meta[6] = times.ChangeTime.QuadPart;
  return h;
}

extern "C" __declspec(dllexport) int maprisma_history_read(
    HANDLE file, int64_t offset, BYTE* bytes, DWORD length) {
  LARGE_INTEGER pos{};
  pos.QuadPart = offset;
  DWORD count = 0;
  if (!SetFilePointerEx(file, pos, nullptr, FILE_BEGIN) ||
      !ReadFile(file, bytes, length, &count, nullptr)) return -1;
  return static_cast<int>(count);
}

// Probe the same byte range as the worker's Dart RandomAccessFile lock.
extern "C" __declspec(dllexport) DWORD maprisma_history_try_lock(HANDLE file) {
  OVERLAPPED offset{};
  if (LockFileEx(file, LOCKFILE_EXCLUSIVE_LOCK | LOCKFILE_FAIL_IMMEDIATELY,
                 0, 1, 0, &offset)) return ERROR_SUCCESS;
  return GetLastError();
}

// Pin each component without delete sharing so path-based log writes stay in
// the private directory until Dart has closed the corresponding descriptor.
extern "C" __declspec(dllexport) void* maprisma_history_pin_directory(const wchar_t* path) {
  if (!LocalPath(path)) return nullptr;
  const std::wstring name(path);
  auto pinned = std::make_unique<PinnedDirectories>();
  size_t end = 2;
  while (end < name.size()) {
    end = name.find(L'\\', end + 1);
    const auto part = name.substr(0, end);
    const auto open_dir = [&]() {
      return CreateFileW(part.c_str(), FILE_READ_ATTRIBUTES,
          FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING,
          FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    };
    HANDLE h = open_dir();
    if (h == INVALID_HANDLE_VALUE && GetLastError() == ERROR_FILE_NOT_FOUND) {
      if (!CreateDirectoryW(part.c_str(), nullptr) && GetLastError() != ERROR_ALREADY_EXISTS)
        return nullptr;
      h = open_dir();
    }
    if (h == INVALID_HANDLE_VALUE) return nullptr;
    pinned->handles.push_back(h);
    BY_HANDLE_FILE_INFORMATION info{};
    if (!GetFileInformationByHandle(h, &info) ||
        !(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ||
        (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) return nullptr;
  }
  return pinned.release();
}

extern "C" __declspec(dllexport) void maprisma_history_unpin_directory(void* pin) {
  delete static_cast<PinnedDirectories*>(pin);
}

// A new config file or backup directory starts with a protected ACL. Its
// owner and LocalSystem retain full access, including for backup children.
static DWORD CreatePrivateConfig(
    const wchar_t* path, const wchar_t* temporary, const BYTE* bytes,
    DWORD size, BOOL directory, BOOL replace, bool inherit_user) {
  if (!LocalPath(path)) return ERROR_INVALID_NAME;
  const std::wstring name(path);
  const auto separator = name.rfind(L'\\');
  if (separator <= 2 || separator + 1 == name.size()) return ERROR_INVALID_NAME;
  std::unique_ptr<PinnedDirectories> pin(static_cast<PinnedDirectories*>(
      maprisma_history_pin_directory(name.substr(0, separator).c_str())));
  if (!pin) return ERROR_ACCESS_DENIED;
  // An elevated process can default to the Administrators group as owner.
  // Our private reader requires the account SID, including after replacement.
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return GetLastError();
  DWORD needed = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &needed);
  std::vector<BYTE> user(needed);
  if (!needed || !GetTokenInformation(token, TokenUser, user.data(), needed, &needed)) {
    const DWORD error = GetLastError();
    CloseHandle(token);
    return error;
  }
  CloseHandle(token);
  LPWSTR sid = nullptr;
  if (!ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER*>(user.data())->User.Sid,
                             &sid)) return GetLastError();
  // Screenshot files inherit the account SID, even when the process token
  // would otherwise assign ownership of each child to Administrators.
  const std::wstring sddl = std::wstring(L"O:") + sid + L"D:P(A;OICI;FA;;;" +
                            (inherit_user ? sid : L"OW") + L")(A;OICI;FA;;;SY)";
  LocalFree(sid);
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(
          sddl.c_str(), SDDL_REVISION_1, &descriptor, nullptr)) return GetLastError();
  SECURITY_ATTRIBUTES security{sizeof(SECURITY_ATTRIBUTES), descriptor, FALSE};
  if (directory) {
    const DWORD error = CreateDirectoryW(path, &security) ? ERROR_SUCCESS : GetLastError();
    LocalFree(descriptor);
    return error;
  }
  const std::wstring tmp(temporary ? temporary : L"");
  if (!LocalPath(temporary) || tmp.substr(0, tmp.rfind(L'\\')) != name.substr(0, separator)
      || tmp == name) {
    LocalFree(descriptor);
    return ERROR_INVALID_NAME;
  }
  HANDLE file = CreateFileW(temporary, GENERIC_WRITE | DELETE, 0, &security,
      CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
  DWORD error = file == INVALID_HANDLE_VALUE ? GetLastError() : ERROR_SUCCESS;
  LocalFree(descriptor);
  if (error) return error;
  DWORD written = 0;
  if (!WriteFile(file, bytes, size, &written, nullptr) || !FlushFileBuffers(file))
    error = GetLastError();
  else if (written != size) error = ERROR_WRITE_FAULT;
  if (!error) {
    const DWORD name_bytes = static_cast<DWORD>(name.size() * sizeof(wchar_t));
    std::vector<BYTE> buffer(sizeof(FILE_RENAME_INFO) + name_bytes);
    auto info = reinterpret_cast<FILE_RENAME_INFO*>(buffer.data());
    info->ReplaceIfExists = replace != FALSE;
    info->FileNameLength = name_bytes;
    memcpy(info->FileName, name.data(), name_bytes);
    if (!SetFileInformationByHandle(file, FileRenameInfo, info,
                                   static_cast<DWORD>(buffer.size()))) error = GetLastError();
  }
  if (error) {
    FILE_DISPOSITION_INFO discard{TRUE};
    SetFileInformationByHandle(file, FileDispositionInfo, &discard, sizeof(discard));
  }
  CloseHandle(file);
  return error;
}

extern "C" __declspec(dllexport) DWORD maprisma_config_create(
    const wchar_t* path, const wchar_t* temporary, const BYTE* bytes,
    DWORD size, BOOL directory, BOOL replace) {
  return CreatePrivateConfig(path, temporary, bytes, size, directory, replace, false);
}

namespace {
// The Windows equivalents of the user and root may administer this path.
bool TrustedPrincipal(PSID sid, PSID user) {
  static const auto installer = [] {
    DWORD bytes = 0, chars = 0;
    SID_NAME_USE kind{};
    const auto account = L"NT SERVICE\\TrustedInstaller";
    LookupAccountNameW(nullptr, account, nullptr, &bytes, nullptr, &chars, &kind);
    std::vector<BYTE> result(bytes);
    std::vector<wchar_t> domain(chars);
    if (!bytes || !LookupAccountNameW(nullptr, account, result.data(), &bytes,
                                      domain.data(), &chars, &kind)) result.clear();
    return result;
  }();
  return EqualSid(sid, user) || (!installer.empty() &&
         EqualSid(sid, const_cast<BYTE*>(installer.data()))) ||
         IsWellKnownSid(sid, WinLocalSystemSid) ||
         IsWellKnownSid(sid, WinBuiltinAdministratorsSid);
}

bool SafeConfigAcl(HANDLE handle, PSID user, bool allow_child_creation,
                   bool private_children = false) {
  PSID owner = nullptr;
  PACL acl = nullptr;
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  if (GetSecurityInfo(handle, SE_FILE_OBJECT,
                      OWNER_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION,
                      &owner, nullptr, &acl, nullptr, &descriptor) != ERROR_SUCCESS)
    return false;
  bool safe = acl && owner && TrustedPrincipal(owner, user);
  GENERIC_MAPPING mapping{FILE_GENERIC_READ, FILE_GENERIC_WRITE,
                          FILE_GENERIC_EXECUTE, FILE_ALL_ACCESS};
  DWORD unsafe = DELETE | WRITE_DAC | WRITE_OWNER | FILE_DELETE_CHILD |
                 FILE_WRITE_ATTRIBUTES | FILE_WRITE_EA;
  if (!allow_child_creation) unsafe |= FILE_WRITE_DATA | FILE_APPEND_DATA;
  bool private_inheritance = false;
  for (DWORD i = 0; safe && i < acl->AceCount; ++i) {
    void* raw = nullptr;
    if (!GetAce(acl, i, &raw)) { safe = false; break; }
    const auto header = static_cast<ACE_HEADER*>(raw);
    if ((!private_children && (header->AceFlags & INHERIT_ONLY_ACE)) ||
        header->AceType == ACCESS_DENIED_ACE_TYPE) continue;
    if (header->AceType != ACCESS_ALLOWED_ACE_TYPE) { safe = false; break; }
    const auto ace = static_cast<ACCESS_ALLOWED_ACE*>(raw);
    DWORD mask = ace->Mask;
    MapGenericMask(&mask, &mapping);
    PSID trustee = &ace->SidStart;
    if (private_children) {
      // Screenshots and notes inherit only user and system grants. Reject
      // other readers too, including grants that apply only to new files.
      if (EqualSid(trustee, user)) {
        if (header->AceFlags & OBJECT_INHERIT_ACE) private_inheritance = true;
      } else if (!IsWellKnownSid(trustee, WinLocalSystemSid) &&
                 !IsWellKnownSid(trustee, WinBuiltinAdministratorsSid)) {
        safe = false;
      }
    }
    if ((mask & unsafe) && !TrustedPrincipal(trustee, user) &&
        !IsWellKnownSid(trustee, WinCreatorOwnerRightsSid)) safe = false;
  }
  LocalFree(descriptor);
  return safe && (!private_children || private_inheritance);
}
}

// Elevated Windows tokens may create files owned by their default owner
// (Administrators) rather than the individual user. Still require a safe ACL.
static bool DownloadOwner(HANDLE file) {
  if (OwnedByUser(file)) return true;
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return false;
  DWORD size = 0;
  GetTokenInformation(token, TokenOwner, nullptr, 0, &size);
  std::vector<BYTE> data(size);
  const bool ok = size && GetTokenInformation(token, TokenOwner, data.data(), size, &size);
  CloseHandle(token);
  if (!ok) return false;
  PSID owner = nullptr;
  PSECURITY_DESCRIPTOR sd = nullptr;
  if (GetSecurityInfo(file, SE_FILE_OBJECT, OWNER_SECURITY_INFORMATION,
                      &owner, nullptr, nullptr, nullptr, &sd) != ERROR_SUCCESS) return false;
  const bool same = owner && EqualSid(owner, reinterpret_cast<TOKEN_OWNER*>(data.data())->Owner);
  LocalFree(sd);
  return same;
}

// Private stores must not retain explicit grants inherited at creation
// under an elevated token. Apply the complete protected DACL by handle.
extern "C" __declspec(dllexport) BOOL maprisma_private_directory_acl(
    const wchar_t* path) {
  if (!LocalPath(path) || wcslen(path) <= 3) return FALSE;
  std::unique_ptr<PinnedDirectories> pin(static_cast<PinnedDirectories*>(
      maprisma_history_pin_directory(path)));
  if (!pin) return FALSE;
  HANDLE dir = CreateFileW(path, READ_CONTROL | WRITE_DAC | WRITE_OWNER | FILE_READ_ATTRIBUTES,
      FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING,
      FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (dir == INVALID_HANDLE_VALUE) return FALSE;
  HANDLE token = nullptr;
  if (!DownloadOwner(dir) ||
      !OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
    CloseHandle(dir);
    return FALSE;
  }
  DWORD bytes = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &bytes);
  std::vector<BYTE> data(bytes);
  const bool ok = bytes && GetTokenInformation(token, TokenUser, data.data(), bytes, &bytes);
  CloseHandle(token);
  LPWSTR sid = nullptr;
  if (!ok || !ConvertSidToStringSidW(
      reinterpret_cast<TOKEN_USER*>(data.data())->User.Sid, &sid)) {
    CloseHandle(dir);
    return FALSE;
  }
  const auto sddl = std::wstring(L"D:P(A;OICI;FA;;;") + sid + L")(A;OICI;FA;;;SY)";
  LocalFree(sid);
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  BOOL applied = FALSE;
  if (ConvertStringSecurityDescriptorToSecurityDescriptorW(
          sddl.c_str(), SDDL_REVISION_1, &descriptor, nullptr)) {
    PACL acl = nullptr;
    BOOL present = FALSE, defaulted = FALSE;
    if (GetSecurityDescriptorDacl(descriptor, &present, &acl, &defaulted) &&
        present && acl) {
      // Preserve access across elevated and ordinary sessions. Propagate
      // inherited permissions to existing store entries as well.
      applied = SetSecurityInfo(dir, SE_FILE_OBJECT,
          OWNER_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION |
          PROTECTED_DACL_SECURITY_INFORMATION,
          reinterpret_cast<TOKEN_USER*>(data.data())->User.Sid,
          nullptr, acl, nullptr) == ERROR_SUCCESS;
    }
    LocalFree(descriptor);
  }
  CloseHandle(dir);
  return applied;
}

// Hold all existing components through the caller's checked read. Only
// model directory creation can request missing path components.
static PinnedDirectories* PinTrustedPath(const wchar_t* path, BOOL* exists,
                                          bool directory, bool create,
                                          bool private_children = false) {
  if (!LocalPath(path) || !exists) return nullptr;
  *exists = FALSE;
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return nullptr;
  DWORD size = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &size);
  std::vector<BYTE> data(size);
  const bool got_user = size && GetTokenInformation(token, TokenUser, data.data(), size, &size);
  CloseHandle(token);
  if (!got_user) return nullptr;
  PSID user = reinterpret_cast<TOKEN_USER*>(data.data())->User.Sid;
  auto pinned = std::make_unique<PinnedDirectories>();
  const std::wstring name(path);
  const auto parent_end = name.rfind(L'\\');
  size_t end = 2;
  for (;;) {
    const bool leaf = end == std::wstring::npos;
    const auto part = name.substr(0, end == 2 ? 3 : end);
    if (create && directory && end != 2 &&
        GetFileAttributesW(part.c_str()) == INVALID_FILE_ATTRIBUTES) {
      if (pinned->handles.empty() || !SafeConfigAcl(pinned->handles.back(), user, false) ||
          !CreateDirectoryW(part.c_str(), nullptr)) return nullptr;
    }
    HANDLE h = CreateFileW(part.c_str(), READ_CONTROL | FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING,
        FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (h == INVALID_HANDLE_VALUE) {
      const auto error = GetLastError();
      if (error == ERROR_FILE_NOT_FOUND && !pinned->handles.empty() &&
          SafeConfigAcl(pinned->handles.back(), user, false)) return pinned.release();
      return nullptr;
    }
    pinned->handles.push_back(h);
    BY_HANDLE_FILE_INFORMATION info{};
    if (GetFileType(h) != FILE_TYPE_DISK || !GetFileInformationByHandle(h, &info) ||
        (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) ||
        ((!leaf || directory) != !!(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) ||
        (directory && leaf && !DownloadOwner(h)) ||
        !SafeConfigAcl(h, user, !leaf && (directory || end != parent_end),
                       leaf && private_children)) return nullptr;
    if (leaf) { *exists = TRUE; return pinned.release(); }
    end = name.find(L'\\', end + 1);
  }
}

extern "C" __declspec(dllexport) void* maprisma_config_pin_read(
    const wchar_t* path, BOOL* exists) {
  return PinTrustedPath(path, exists, false, false);
}

extern "C" __declspec(dllexport) void* maprisma_model_directory(
    const wchar_t* path, BOOL create, BOOL* exists) {
  return PinTrustedPath(path, exists, true, create != FALSE);
}

// Check the complete parent chain before creating a destination. Supply
// the private DACL at creation, never modify an existing directory, and
// hold all components against substitution until the picture or note closes.
extern "C" __declspec(dllexport) void* maprisma_screenshot_directory(
    const wchar_t* path) {
  BOOL exists = FALSE;
  std::unique_ptr<PinnedDirectories> pin(
      PinTrustedPath(path, &exists, true, false, true));
  if (!pin) return nullptr;
  if (exists) return pin.release();
  if (CreatePrivateConfig(path, nullptr, nullptr, 0, TRUE, FALSE, true) != ERROR_SUCCESS)
    return nullptr;
  std::unique_ptr<PinnedDirectories> created(
      PinTrustedPath(path, &exists, true, false, true));
  return exists ? created.release() : nullptr;
}

// The parent chain stays pinned until the download closes. A writer opens
// exclusively for changes, including rename, before any bytes are consumed.
extern "C" __declspec(dllexport) HANDLE maprisma_model_open(
    const wchar_t* path, int mode, void** pin) {
  if (!LocalPath(path) || !pin) return nullptr;
  const std::wstring name(path);
  const auto separator = name.rfind(L'\\');
  if (separator <= 2 || separator + 1 == name.size()) return nullptr;
  BOOL exists = FALSE;
  std::unique_ptr<PinnedDirectories> dirs(PinTrustedPath(
      name.substr(0, separator).c_str(), &exists, true, false));
  if (!dirs || !exists) return nullptr;
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return nullptr;
  DWORD size = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &size);
  std::vector<BYTE> data(size);
  const bool ok = size && GetTokenInformation(token, TokenUser, data.data(), size, &size);
  CloseHandle(token);
  if (!ok) return nullptr;
  HANDLE file = CreateFileW(path, GENERIC_READ | (mode ? GENERIC_WRITE | DELETE : 0),
      FILE_SHARE_READ, nullptr, mode == 2 ? CREATE_NEW : OPEN_EXISTING,
      FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (file == INVALID_HANDLE_VALUE) return nullptr;
  dirs->handles.push_back(file);
  BY_HANDLE_FILE_INFORMATION info{};
  if (GetFileType(file) != FILE_TYPE_DISK || !GetFileInformationByHandle(file, &info) ||
      info.nNumberOfLinks != 1 || !DownloadOwner(file) ||
      (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) ||
      !SafeConfigAcl(file, reinterpret_cast<TOKEN_USER*>(data.data())->User.Sid, false))
    return nullptr;
  *pin = dirs.release();
  return file;
}

extern "C" __declspec(dllexport) BOOL maprisma_model_stat(HANDLE file, int64_t* meta) {
  BY_HANDLE_FILE_INFORMATION info{};
  if (!GetFileInformationByHandle(file, &info) || info.nNumberOfLinks != 1) return FALSE;
  meta[0] = info.dwVolumeSerialNumber;
  meta[1] = (static_cast<uint64_t>(info.nFileIndexHigh) << 32) | info.nFileIndexLow;
  meta[2] = (static_cast<uint64_t>(info.nFileSizeHigh) << 32) | info.nFileSizeLow;
  return TRUE;
}

extern "C" __declspec(dllexport) BOOL maprisma_model_append(
    HANDLE file, BYTE* bytes, DWORD size) {
  LARGE_INTEGER end{};
  DWORD written = 0;
  return SetFilePointerEx(file, end, nullptr, FILE_END) &&
         WriteFile(file, bytes, size, &written, nullptr) && written == size;
}

extern "C" __declspec(dllexport) BOOL maprisma_model_reset(HANDLE file) {
  LARGE_INTEGER start{};
  return SetFilePointerEx(file, start, nullptr, FILE_BEGIN) && SetEndOfFile(file);
}

// Rename the checked handle, not a path looked up again. Dart restricts
// targets to the same pinned parent. Null discards this staging file.
extern "C" __declspec(dllexport) DWORD maprisma_model_publish(
    HANDLE file, const wchar_t* target, BOOL replace) {
  if (!target) {
    FILE_DISPOSITION_INFO discard{TRUE};
    return SetFileInformationByHandle(file, FileDispositionInfo, &discard, sizeof(discard))
        ? ERROR_SUCCESS : GetLastError();
  }
  if (!LocalPath(target)) return ERROR_INVALID_NAME;
  const DWORD bytes = static_cast<DWORD>(wcslen(target) * sizeof(wchar_t));
  std::vector<BYTE> buffer(sizeof(FILE_RENAME_INFO) + bytes);
  auto rename = reinterpret_cast<FILE_RENAME_INFO*>(buffer.data());
  rename->ReplaceIfExists = replace;
  rename->FileNameLength = bytes;
  memcpy(rename->FileName, target, bytes);
  return SetFileInformationByHandle(file, FileRenameInfo, rename,
      static_cast<DWORD>(buffer.size())) ? ERROR_SUCCESS : GetLastError();
}

// Read-only local model discovery. Hold every ancestor without delete sharing
// during enumeration. Never create missing directories or follow a junction.
namespace {
struct ModelDirectory {
  PinnedDirectories pins;
  HANDLE search = INVALID_HANDLE_VALUE;
  WIN32_FIND_DATAW entry{};
  bool first = true;
  ~ModelDirectory() { if (search != INVALID_HANDLE_VALUE) FindClose(search); }
};
bool ModelPath(const wchar_t* path, PinnedDirectories& pins, bool directory,
               int64_t* stamp) {
  if (!LocalPath(path)) return false;
  std::wstring name(path);
  if (name.find_first_of(L"/*?") != std::wstring::npos) return false;
  size_t start = 3;
  for (;;) {
    const auto end = name.find(L'\\', start);
    const auto part = name.substr(start, end - start);
    if (name.size() > 3 && (part.empty() || part.back() == L'.' || part.back() == L' '))
      return false;
    HANDLE h = CreateFileW(name.substr(0, end).c_str(), FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING,
        FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    pins.handles.push_back(h);
    BY_HANDLE_FILE_INFORMATION info{};
    if (GetFileType(h) != FILE_TYPE_DISK || !GetFileInformationByHandle(h, &info) ||
        (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) ||
        !!(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) !=
            (directory || end != std::wstring::npos)) return false;
    if (end == std::wstring::npos) {
      stamp[0] = info.dwVolumeSerialNumber;
      stamp[1] = (uint64_t(info.nFileIndexHigh) << 32) | info.nFileIndexLow;
      stamp[2] = (uint64_t(info.nFileSizeHigh) << 32) | info.nFileSizeLow;
      stamp[3] = (uint64_t(info.ftLastWriteTime.dwHighDateTime) << 32) |
                 info.ftLastWriteTime.dwLowDateTime;
      return true;
    }
    start = end + 1;
  }
}
}
#define MAP_API extern "C" __declspec(dllexport)
MAP_API BOOL model_stamp(const wchar_t* path, BOOL directory, int64_t* stamp) {
  PinnedDirectories pins;
  return ModelPath(path, pins, directory != FALSE, stamp);
}
MAP_API ModelDirectory* model_directory(const wchar_t* path, int64_t* stamp) {
  auto dir = std::make_unique<ModelDirectory>();
  if (!ModelPath(path, dir->pins, true, stamp)) return nullptr;
  std::wstring pattern(path);
  if (pattern.back() != L'\\') pattern += L'\\';
  dir->search = FindFirstFileW((pattern + L"*").c_str(), &dir->entry);
  if (dir->search == INVALID_HANDLE_VALUE && GetLastError() != ERROR_FILE_NOT_FOUND)
    return nullptr;
  return dir.release();
}
MAP_API int model_next(ModelDirectory* dir, wchar_t* name) {
  if (dir->search == INVALID_HANDLE_VALUE) return 0;
  if (!dir->first && !FindNextFileW(dir->search, &dir->entry))
    return GetLastError() == ERROR_NO_MORE_FILES ? 0 : -1;
  dir->first = false;
  const auto attrs = dir->entry.dwFileAttributes;
  if (attrs & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DEVICE | FILE_ATTRIBUTE_OFFLINE))
    return 3;
  wcscpy_s(name, MAX_PATH, dir->entry.cFileName);
  return attrs & FILE_ATTRIBUTE_DIRECTORY ? 2 : 1;
}
MAP_API void model_close(ModelDirectory* dir) { delete dir; }
MAP_API BOOL model_volume(const wchar_t* path, DWORD* serial, wchar_t* fs) {
  return LocalPath(path) && GetVolumeInformationW(path, nullptr, 0, serial,
      nullptr, nullptr, fs, MAX_PATH);
}
MAP_API BOOL model_space(const wchar_t* path, int64_t* values) {
  PinnedDirectories pins;
  int64_t stamp[4];
  ULARGE_INTEGER available{}, total{};
  if (!ModelPath(path, pins, true, stamp) ||
      !GetDiskFreeSpaceExW(path, &available, &total, nullptr)) return FALSE;
  values[0] = available.QuadPart;
  values[1] = total.QuadPart;
  return TRUE;
}

#include <dxgi.h>
MAP_API int model_gpu(UINT index, wchar_t* name, int64_t* vram) {
  IDXGIFactory1* factory = nullptr;
  if (FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&factory)))) return -1;
  IDXGIAdapter1* adapter = nullptr;
  HRESULT hr = factory->EnumAdapters1(index, &adapter);
  factory->Release();
  if (FAILED(hr)) return -1;
  DXGI_ADAPTER_DESC1 desc{};
  hr = adapter->GetDesc1(&desc);
  adapter->Release();
  if (FAILED(hr) || (desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE)) return 0;
  wcscpy_s(name, 128, desc.Description);
  *vram = desc.DedicatedVideoMemory;
  return static_cast<int>(desc.VendorId);
}
