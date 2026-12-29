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
extern "C" __declspec(dllexport) DWORD maprisma_config_create(
    const wchar_t* path, const wchar_t* temporary, const BYTE* bytes,
    DWORD size, BOOL directory, BOOL replace) {
  if (!LocalPath(path)) return ERROR_INVALID_NAME;
  const std::wstring name(path);
  const auto separator = name.rfind(L'\\');
  if (separator <= 2 || separator + 1 == name.size()) return ERROR_INVALID_NAME;
  std::unique_ptr<PinnedDirectories> pin(static_cast<PinnedDirectories*>(
      maprisma_history_pin_directory(name.substr(0, separator).c_str())));
  if (!pin) return ERROR_ACCESS_DENIED;
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(
          L"D:P(A;OICI;FA;;;OW)(A;OICI;FA;;;SY)", SDDL_REVISION_1,
          &descriptor, nullptr)) return GetLastError();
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

bool SafeConfigAcl(HANDLE handle, PSID user, bool allow_child_creation) {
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
  for (DWORD i = 0; safe && i < acl->AceCount; ++i) {
    void* raw = nullptr;
    if (!GetAce(acl, i, &raw)) { safe = false; break; }
    const auto header = static_cast<ACE_HEADER*>(raw);
    if ((header->AceFlags & INHERIT_ONLY_ACE) ||
        header->AceType == ACCESS_DENIED_ACE_TYPE) continue;
    if (header->AceType != ACCESS_ALLOWED_ACE_TYPE) { safe = false; break; }
    const auto ace = static_cast<ACCESS_ALLOWED_ACE*>(raw);
    DWORD mask = ace->Mask;
    MapGenericMask(&mask, &mapping);
    PSID trustee = &ace->SidStart;
    if ((mask & unsafe) && !TrustedPrincipal(trustee, user) &&
        !IsWellKnownSid(trustee, WinCreatorOwnerRightsSid)) safe = false;
  }
  LocalFree(descriptor);
  return safe;
}
}

// Hold all existing components through the caller's checked read. Never
// create a directory while inspecting a provider configuration.
extern "C" __declspec(dllexport) void* maprisma_config_pin_read(
    const wchar_t* path, BOOL* exists) {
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
        (leaf == !!(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) ||
        !SafeConfigAcl(h, user, !leaf && end != parent_end)) return nullptr;
    if (leaf) { *exists = TRUE; return pinned.release(); }
    end = name.find(L'\\', end + 1);
  }
}
