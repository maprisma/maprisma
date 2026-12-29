#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <iphlpapi.h>
#include <vector>

namespace {
class Handle {
 public:
  HANDLE value = nullptr;
  ~Handle() { if (value) CloseHandle(value); }
};

bool userOf(HANDLE process, std::vector<BYTE>& tokenUser) {
  Handle token;
  if (!OpenProcessToken(process, TOKEN_QUERY, &token.value)) return false;
  DWORD size = 0;
  GetTokenInformation(token.value, TokenUser, nullptr, 0, &size);
  if (!size) return false;
  tokenUser.resize(size);
  return GetTokenInformation(token.value, TokenUser, tokenUser.data(), size, &size) != FALSE;
}

bool owned(DWORD pid, LARGE_INTEGER created, PSID user) {
  Handle process;
  process.value = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  FILETIME start, exit, kernel, cpu;
  if (!process.value || created.QuadPart <= 0 ||
      !GetProcessTimes(process.value, &start, &exit, &kernel, &cpu)) return false;
  ULARGE_INTEGER time;
  time.LowPart = start.dwLowDateTime;
  time.HighPart = start.dwHighDateTime;
  if (time.QuadPart > static_cast<ULONGLONG>(created.QuadPart)) return false;
  std::vector<BYTE> other;
  return userOf(process.value, other) &&
      EqualSid(user, reinterpret_cast<TOKEN_USER*>(other.data())->User.Sid);
}

template <typename Table, typename Matches>
bool inspect(ULONG family, Matches matches, PSID user, bool& found) {
  DWORD size = 0;
  std::vector<BYTE> bytes;
  for (int attempt = 0; attempt < 4; ++attempt) {
    auto result = GetExtendedTcpTable(bytes.empty() ? nullptr : bytes.data(), &size,
        FALSE, family, TCP_TABLE_OWNER_MODULE_ALL, 0);
    if (result == ERROR_INSUFFICIENT_BUFFER) {
      if (!size || size > 64 * 1024 * 1024) return false;
      bytes.resize(size);
      continue;
    }
    if (family == AF_INET6 && result == ERROR_NOT_SUPPORTED) {
      // An unavailable table is safe to omit only when IPv6 sockets themselves
      // cannot exist. An unreadable table on a dual-stack host stays unknown.
      SOCKET probe = socket(AF_INET6, SOCK_STREAM, IPPROTO_TCP);
      if (probe == INVALID_SOCKET) return WSAGetLastError() == WSAEAFNOSUPPORT;
      closesocket(probe);
      return false;
    }
    if (result != NO_ERROR || bytes.empty()) return false;
    const auto* table = reinterpret_cast<const Table*>(bytes.data());
    for (DWORD i = 0; i < table->dwNumEntries; ++i) {
      const auto& row = table->table[i];
      if (!matches(row)) continue;
      if (!owned(row.dwOwningPid, row.liCreateTimestamp, user)) return false;
      found = true;
    }
    return true;
  }
  return false;
}
}

// 1 = every matching endpoint belongs to this user, 0 = no row yet,
// -1 = foreign owner or unknown. A zero client port selects the listener.
extern "C" __declspec(dllexport) int maprisma_loopback_owner(int port, int client) {
  if (port < 1 || port > 65535 || client < 0 || client > 65535) return -1;
  try {
    std::vector<BYTE> me;
    if (!userOf(GetCurrentProcess(), me)) return -1;
    const auto user = reinterpret_cast<TOKEN_USER*>(me.data())->User.Sid;
    const DWORD loop = htonl(INADDR_LOOPBACK);
    bool found = false;
    auto stateAndPort = [=](const auto& row) {
      return ntohs(static_cast<u_short>(row.dwLocalPort)) == port &&
          (client ? row.dwState == MIB_TCP_STATE_ESTAB &&
              ntohs(static_cast<u_short>(row.dwRemotePort)) == client :
              row.dwState == MIB_TCP_STATE_LISTEN);
    };
    if (!inspect<MIB_TCPTABLE_OWNER_MODULE>(AF_INET, [&](const auto& row) {
      return stateAndPort(row) && (client ? row.dwLocalAddr == loop &&
          row.dwRemoteAddr == loop : row.dwLocalAddr == 0 || row.dwLocalAddr == loop);
    }, user, found)) return -1;
    const BYTE mapped[16] = {0,0,0,0,0,0,0,0,0,0,0xff,0xff,127,0,0,1};
    const BYTE any[16] = {};
    if (!inspect<MIB_TCP6TABLE_OWNER_MODULE>(AF_INET6, [&](const auto& row) {
      return stateAndPort(row) && (client ? !memcmp(row.ucLocalAddr, mapped, 16) &&
          !memcmp(row.ucRemoteAddr, mapped, 16) : !memcmp(row.ucLocalAddr, any, 16) ||
          !memcmp(row.ucLocalAddr, mapped, 16));
    }, user, found)) return -1;
    return found ? 1 : 0;
  } catch (...) {
    return -1;
  }
}
