#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <memory>
#include <shellapi.h>
#include <winternl.h>
#include <sddl.h>
#include <wtsapi32.h>
#include <vector>
#include <string>

#define API extern "C" __declspec(dllexport)
struct Handle {
  HANDLE h = nullptr;
  ~Handle() { reset(); }
  void reset() { if (h && h != INVALID_HANDLE_VALUE) CloseHandle(h); h = nullptr; }
};
static const std::wstring& probe_prefix();
static std::wstring probe_job_name(DWORD worker);
struct Terminal {
  Handle input, output, process, job, probe, probe_presence;
  HPCON console = nullptr;
  ~Terminal() {
    job.reset();
    if (process.h) WaitForSingleObject(process.h, 1500);
    input.reset(); output.reset();
    if (console) ClosePseudoConsole(console);
  }
};
struct Attributes {
  LPPROC_THREAD_ATTRIBUTE_LIST value = nullptr;
  ~Attributes() { if (value) DeleteProcThreadAttributeList(value); }
};

static Terminal* start_session(const wchar_t* exe, wchar_t* command,
    const wchar_t* cwd, wchar_t* environment, const wchar_t* stdin_file, DWORD* pid, bool rpc, bool merge = false) {
  auto t = std::make_unique<Terminal>();
  Handle in, out, errors;
  const bool redirected = stdin_file || rpc;
  // Redirected question files must retain EOF semantics. Ordinary interactive
  // sessions use ConPTY for VT output, input processing and terminal resize.
  SECURITY_ATTRIBUTES inherit{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
  auto sa = redirected ? &inherit : nullptr;
  if (!CreatePipe(&t->output.h, &out.h, sa, 65536)) return nullptr;
  if (rpc) {
    // Separate byte pipes for JSON lines. No console echo or stderr in the
    // protocol. Only the child ends are inherited.
    if (!CreatePipe(&in.h, &t->input.h, sa, 65536) ||
        !SetHandleInformation(t->input.h, HANDLE_FLAG_INHERIT, 0) ||
        !SetHandleInformation(t->output.h, HANDLE_FLAG_INHERIT, 0)) return nullptr;
    errors.h = CreateFileW(L"NUL", GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
        sa, OPEN_EXISTING, 0, nullptr);
    if (errors.h == INVALID_HANDLE_VALUE) return nullptr;
  } else if (stdin_file) {
    in.h = CreateFileW(stdin_file, GENERIC_READ, FILE_SHARE_READ, &inherit,
        OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    BY_HANDLE_FILE_INFORMATION info{};
    if (!GetFileInformationByHandle(in.h, &info) ||
        (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)))
      return nullptr;
    if (!SetHandleInformation(t->output.h, HANDLE_FLAG_INHERIT, 0)) return nullptr;
  } else {
    if (!CreatePipe(&in.h, &t->input.h, nullptr, 65536) ||
        FAILED(CreatePseudoConsole({80,24}, in.h, out.h, 0, &t->console))) return nullptr;
    DWORD mode = PIPE_NOWAIT;
    if (!SetNamedPipeHandleState(t->input.h, &mode, nullptr, nullptr)) return nullptr;
  }
  SIZE_T bytes = 0;
  InitializeProcThreadAttributeList(nullptr, 1, 0, &bytes);
  std::vector<unsigned char> storage(bytes);
  Attributes attrs;
  auto list = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(storage.data());
  if (!InitializeProcThreadAttributeList(list, 1, 0, &bytes)) return nullptr;
  attrs.value = list;
  STARTUPINFOEXW si{}; si.StartupInfo.cb = sizeof(si); si.lpAttributeList = list;
  // Explicit null handles prevent the caller's redirected stdin/stdout from
  // overriding the new console. Verified from a redirected Dart worker.
  si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
  HANDLE handles[] = {in.h, out.h, errors.h};
  if (redirected) {
    si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    si.StartupInfo.hStdInput = in.h;
    si.StartupInfo.hStdOutput = out.h;
    si.StartupInfo.hStdError = rpc && !merge ? errors.h : out.h;
    if (!UpdateProcThreadAttribute(list,0,PROC_THREAD_ATTRIBUTE_HANDLE_LIST,handles,(rpc && !merge ? 3 : 2) * sizeof(HANDLE),nullptr,nullptr)) return nullptr;
  } else if (!UpdateProcThreadAttribute(list,0,PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE,t->console,sizeof(HPCON),nullptr,nullptr)) return nullptr;
  t->job.h = CreateJobObjectW(nullptr, nullptr);
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
  limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
  if (!SetInformationJobObject(t->job.h,JobObjectExtendedLimitInformation,&limits,sizeof(limits))) return nullptr;
  PROCESS_INFORMATION pi{};
  if (!CreateProcessW(exe,command,nullptr,nullptr,redirected,
      EXTENDED_STARTUPINFO_PRESENT | CREATE_SUSPENDED | CREATE_UNICODE_ENVIRONMENT |
      (redirected ? CREATE_NO_WINDOW : 0),environment,cwd,&si.StartupInfo,&pi)) return nullptr;
  t->process.h = pi.hProcess;
  Handle thread; thread.h = pi.hThread;
  // Each worker has its own probe job below its existing job hierarchy.
  // Each terminal's inner job still owns its independent lifetime.
  for (const wchar_t* item = environment; item && *item; item += wcslen(item) + 1) {
    if (_wcsicmp(item, L"MAPRISMA_NO_PROVIDERS=1") != 0) continue;
    const auto name = probe_job_name(GetCurrentProcessId());
    if (!name.empty()) {
      t->probe.h = CreateJobObjectW(nullptr, name.c_str());
      t->probe_presence.h = CreateEventW(nullptr, TRUE, TRUE, probe_prefix().c_str());
    }
    if (!t->probe.h || !t->probe_presence.h || !AssignProcessToJobObject(t->probe.h, pi.hProcess)) {
      TerminateProcess(pi.hProcess, 1);
      return nullptr;
    }
    break;
  }
  if (!AssignProcessToJobObject(t->job.h,pi.hProcess) || ResumeThread(thread.h)==DWORD(-1)) {
    TerminateProcess(pi.hProcess,1); return nullptr;
  }
  *pid = pi.dwProcessId;
  return t.release();
}
API Terminal* terminal_start(const wchar_t* exe, wchar_t* command,
    const wchar_t* cwd, wchar_t* environment, const wchar_t* stdin_file, DWORD* pid) {
  return start_session(exe, command, cwd, environment, stdin_file, pid, false);
}
API Terminal* rpc_start(const wchar_t* exe, wchar_t* command,
    const wchar_t* cwd, wchar_t* environment, const wchar_t*, DWORD* pid) {
  return start_session(exe, command, cwd, environment, nullptr, pid, true);
}
API Terminal* merged_start(const wchar_t* exe, wchar_t* command,
    const wchar_t* cwd, wchar_t* environment, const wchar_t*, DWORD* pid) {
  return start_session(exe, command, cwd, environment, nullptr, pid, true, true);
}
API int terminal_poll(Terminal* t) {
  if (WaitForSingleObject(t->process.h,0) != WAIT_OBJECT_0) return -1;
  DWORD code = 1; GetExitCodeProcess(t->process.h,&code);
  return static_cast<int>(code & 0x7fffffff);
}
API int terminal_read(Terminal* t, char* buffer, DWORD capacity) {
  DWORD ready=0, read=0;
  if (!PeekNamedPipe(t->output.h,nullptr,0,nullptr,&ready,nullptr)) return -1;
  if (!ready) return 0;
  return ReadFile(t->output.h,buffer,(ready<capacity?ready:capacity),&read,nullptr) ? static_cast<int>(read) : -1;
}
API int terminal_write(Terminal* t, const char* buffer, DWORD size) {
  DWORD written=0;
  return t->input.h && WriteFile(t->input.h,buffer,size,&written,nullptr) ? static_cast<int>(written) : 0;
}
API void terminal_resize(Terminal* t, short cols, short rows) {
  if (t->console) ResizePseudoConsole(t->console,{cols,rows});
}
API void terminal_stop(Terminal* t) { delete t; }

#include <aclapi.h>
// Return a pinned, non-reparse handle owned by this user. All metadata and
// ranged reads below refer to that same opened file.
API HANDLE owned_open(const wchar_t* path, int flags, unsigned long long* values) {
  Handle file, token;
  file.h = CreateFileW(path, READ_CONTROL | FILE_READ_ATTRIBUTES | ((flags & 1) ? GENERIC_READ : 0),
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING,
      FILE_FLAG_BACKUP_SEMANTICS | ((flags & 2) ? 0 : FILE_FLAG_OPEN_REPARSE_POINT), nullptr);
  BY_HANDLE_FILE_INFORMATION info{};
  if (!GetFileInformationByHandle(file.h,&info) ||
      (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) ||
      !OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token.h)) return nullptr;
  DWORD bytes=0;
  GetTokenInformation(token.h,TokenUser,nullptr,0,&bytes);
  std::vector<unsigned char> storage(bytes);
  if (!GetTokenInformation(token.h,TokenUser,storage.data(),bytes,&bytes)) return nullptr;
  PSID owner=nullptr; PSECURITY_DESCRIPTOR descriptor=nullptr;
  if (GetSecurityInfo(file.h,SE_FILE_OBJECT,OWNER_SECURITY_INFORMATION,&owner,
      nullptr,nullptr,nullptr,&descriptor)!=ERROR_SUCCESS) return nullptr;
  bool own=owner && EqualSid(owner,reinterpret_cast<TOKEN_USER*>(storage.data())->User.Sid);
  if (!own && owner) {
    // Elevated Windows processes may create files under their token's
    // default owner (the Administrators group).
    GetTokenInformation(token.h,TokenOwner,nullptr,0,&bytes);
    storage.resize(bytes);
    if(GetTokenInformation(token.h,TokenOwner,storage.data(),bytes,&bytes))
      own = EqualSid(owner,reinterpret_cast<TOKEN_OWNER*>(storage.data())->Owner);
  }
  LocalFree(descriptor);
  if (!own) return nullptr;
  values[0]=info.dwVolumeSerialNumber; values[1]=info.nFileIndexHigh; values[2]=info.nFileIndexLow;
  values[3]=(static_cast<unsigned long long>(info.nFileSizeHigh)<<32)|info.nFileSizeLow;
  values[4]=(static_cast<unsigned long long>(info.ftLastWriteTime.dwHighDateTime)<<32)|info.ftLastWriteTime.dwLowDateTime;
  values[5]=info.dwFileAttributes; values[6]=info.nNumberOfLinks;
  auto result=file.h; file.h=nullptr; return result;
}
API int owned_read(HANDLE file, long long offset, unsigned char* buffer, DWORD size) {
  LARGE_INTEGER pos; pos.QuadPart=offset;
  DWORD read=0;
  if(!SetFilePointerEx(file,pos,nullptr,FILE_BEGIN) || !ReadFile(file,buffer,size,&read,nullptr)) return -1;
  return static_cast<int>(read);
}
API void owned_close(HANDLE file) { CloseHandle(file); }

#include <tlhelp32.h>
static std::vector<BYTE> user_token(HANDLE process) {
  Handle token;
  if (!OpenProcessToken(process, TOKEN_QUERY, &token.h)) return {};
  DWORD bytes = 0;
  GetTokenInformation(token.h, TokenUser, nullptr, 0, &bytes);
  std::vector<BYTE> data(bytes);
  if (!bytes || !GetTokenInformation(token.h, TokenUser, data.data(), bytes, &bytes)) return {};
  return data;
}
static const std::wstring& probe_prefix() {
  static const std::wstring name = [] {
    auto token = user_token(GetCurrentProcess());
    LPWSTR sid = nullptr;
    if (token.empty() || !ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER*>(token.data())->User.Sid, &sid))
      return std::wstring();
    std::wstring value = std::wstring(L"Local\\Maprisma-Probes-") + sid;
    LocalFree(sid);
    return value;
  }();
  return name;
}
static std::wstring probe_job_name(DWORD worker) {
  const auto& prefix = probe_prefix();
  return prefix.empty() ? std::wstring() : prefix + L"-" + std::to_wstring(worker);
}
using ProbeJobs = std::vector<std::unique_ptr<Handle>>;
API ProbeJobs* open_probe_jobs(WTS_PROCESS_INFOW* processes, DWORD count, DWORD session) {
  const auto& prefix = probe_prefix();
  Handle presence;
  if (!prefix.empty()) presence.h = OpenEventW(SYNCHRONIZE, FALSE, prefix.c_str());
  if (!presence.h) return nullptr;
  auto jobs = std::make_unique<ProbeJobs>();
  for (DWORD i = 0; i < count; ++i) {
    if (processes[i].SessionId != session) continue;
    const auto name = probe_job_name(processes[i].ProcessId);
    HANDLE job = OpenJobObjectW(JOB_OBJECT_QUERY, FALSE, name.c_str());
    if (!job) continue;
    auto handle = std::make_unique<Handle>();
    handle->h = job;
    jobs->push_back(std::move(handle));
  }
  return jobs.release();
}
API void close_probe_jobs(ProbeJobs* jobs) { delete jobs; }
static bool same_user(HANDLE process) {
  static const auto self = user_token(GetCurrentProcess());
  const auto other = user_token(process);
  if (self.empty() || other.empty()) return false;
  return EqualSid(reinterpret_cast<const TOKEN_USER*>(self.data())->User.Sid,
                  reinterpret_cast<const TOKEN_USER*>(other.data())->User.Sid);
}
// Query only a same-user candidate's command line. The caller releases the
// CommandLineToArgvW allocation through process_args_free.
API LPWSTR* process_args(HANDLE process, int* argc, const ProbeJobs* probes) {
  if (!same_user(process)) return nullptr;
  if (probes) {
    for (const auto& job : *probes) {
      BOOL member = FALSE;
      if (IsProcessInJob(process, job->h, &member) && member) return nullptr;
    }
  }
  using Query = NTSTATUS (NTAPI*)(HANDLE, ULONG, PVOID, ULONG, PULONG);
  static auto query = reinterpret_cast<Query>(GetProcAddress(
      GetModuleHandleW(L"ntdll.dll"), "NtQueryInformationProcess"));
  if (!query) return nullptr;
  constexpr ULONG command_line_info = 60;
  ULONG bytes = 0;
  query(process, command_line_info, nullptr, 0, &bytes);
  if (bytes < sizeof(UNICODE_STRING) || bytes > 128 * 1024) return nullptr;
  std::vector<BYTE> buffer(bytes);
  if (query(process, command_line_info, buffer.data(), bytes, &bytes) < 0) return nullptr;
  const auto* line = reinterpret_cast<const UNICODE_STRING*>(buffer.data());
  if (!line->Buffer || !line->Length) return nullptr;
  const std::wstring text(line->Buffer, line->Length / sizeof(wchar_t));
  return CommandLineToArgvW(text.c_str(), argc);
}
API void process_args_free(LPWSTR* args) { LocalFree(args); }
API int terminal_contains(Terminal* terminal, DWORD id, unsigned long long birth) {
  Handle process;
  process.h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, id);
  FILETIME created{}, exited{}, kernel{}, user{};
  BOOL member = FALSE;
  return process.h && GetProcessTimes(process.h,&created,&exited,&kernel,&user) &&
      ((static_cast<unsigned long long>(created.dwHighDateTime) << 32) | created.dwLowDateTime) == birth &&
      IsProcessInJob(process.h, terminal->job.h, &member) && member;
}
API DWORD owned_parent(DWORD id) {
  Handle snapshot;
  snapshot.h = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0);
  PROCESSENTRY32W e{}; e.dwSize=sizeof(e);
  if (!Process32FirstW(snapshot.h,&e)) return 0;
  do {
    if (e.th32ProcessID != id) continue;
    Handle child, parent;
    child.h=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,id);
    parent.h=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,e.th32ParentProcessID);
    FILETIME c{},p{},unused1{},unused2{},unused3{};
    if (!same_user(child.h) || !same_user(parent.h) || !GetProcessTimes(child.h,&c,&unused1,&unused2,&unused3) ||
        !GetProcessTimes(parent.h,&p,&unused1,&unused2,&unused3) || CompareFileTime(&p,&c)>0) return 0;
    return e.th32ParentProcessID;
  } while (Process32NextW(snapshot.h,&e));
  return 0;
}

API int terminal_external(const wchar_t* exe,wchar_t* command,const wchar_t* cwd,wchar_t* env) {
  STARTUPINFOW si{}; si.cb=sizeof(si);
  PROCESS_INFORMATION pi{};
  if(!CreateProcessW(exe,command,nullptr,nullptr,FALSE,CREATE_NEW_CONSOLE | CREATE_UNICODE_ENVIRONMENT,
                     env,cwd,&si,&pi)) return 0;
  CloseHandle(pi.hThread); CloseHandle(pi.hProcess); return 1;
}

API void terminal_eof(Terminal* t) { t->input.reset(); }
