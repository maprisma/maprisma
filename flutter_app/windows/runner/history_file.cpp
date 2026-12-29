// Owned, local activity history. Inspect and read the same opened file.
#include <windows.h>
#include <aclapi.h>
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
  if (h == INVALID_HANDLE_VALUE) return nullptr;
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
