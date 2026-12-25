#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <memory>
#include <vector>
#include <string>

#define API extern "C" __declspec(dllexport)
struct Handle {
  HANDLE h = nullptr;
  ~Handle() { reset(); }
  void reset() { if (h && h != INVALID_HANDLE_VALUE) CloseHandle(h); h = nullptr; }
};
struct Terminal {
  Handle input, output, process, job;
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

API Terminal* terminal_start(const wchar_t* exe, wchar_t* command,
    const wchar_t* cwd, wchar_t* environment, const wchar_t* stdin_file, DWORD* pid) {
  auto t = std::make_unique<Terminal>();
  Handle in, out;
  // Redirected question files must retain EOF semantics. Ordinary interactive
  // sessions use ConPTY for VT output, input processing and terminal resize.
  SECURITY_ATTRIBUTES inherit{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
  auto sa = stdin_file ? &inherit : nullptr;
  if (!CreatePipe(&t->output.h, &out.h, sa, 65536)) return nullptr;
  if (stdin_file) {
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
  HANDLE handles[] = {in.h, out.h};
  if (stdin_file) {
    si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    si.StartupInfo.hStdInput = in.h;
    si.StartupInfo.hStdOutput = si.StartupInfo.hStdError = out.h;
    if (!UpdateProcThreadAttribute(list,0,PROC_THREAD_ATTRIBUTE_HANDLE_LIST,handles,sizeof(handles),nullptr,nullptr)) return nullptr;
  } else if (!UpdateProcThreadAttribute(list,0,PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE,t->console,sizeof(HPCON),nullptr,nullptr)) return nullptr;
  t->job.h = CreateJobObjectW(nullptr, nullptr);
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
  limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
  if (!SetInformationJobObject(t->job.h,JobObjectExtendedLimitInformation,&limits,sizeof(limits))) return nullptr;
  PROCESS_INFORMATION pi{};
  if (!CreateProcessW(exe,command,nullptr,nullptr,stdin_file != nullptr,
      EXTENDED_STARTUPINFO_PRESENT | CREATE_SUSPENDED | CREATE_UNICODE_ENVIRONMENT |
      (stdin_file ? CREATE_NO_WINDOW : 0),environment,cwd,&si.StartupInfo,&pi)) return nullptr;
  t->process.h = pi.hProcess;
  Handle thread; thread.h = pi.hThread;
  if (!AssignProcessToJobObject(t->job.h,pi.hProcess) || ResumeThread(thread.h)==DWORD(-1)) {
    TerminateProcess(pi.hProcess,1); return nullptr;
  }
  *pid = pi.dwProcessId;
  return t.release();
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
    if (!GetProcessTimes(child.h,&c,&unused1,&unused2,&unused3) ||
        !GetProcessTimes(parent.h,&p,&unused1,&unused2,&unused3) || CompareFileTime(&p,&c)>0) return 0;
    return e.th32ParentProcessID;
  } while (Process32NextW(snapshot.h,&e));
  return 0;
}

API int terminal_external(const wchar_t* exe,wchar_t* command,const wchar_t* cwd,wchar_t* env) {
  STARTUPINFOW si{}; si.cb=sizeof(si); si.dwFlags=STARTF_USESTDHANDLES;
  PROCESS_INFORMATION pi{};
  if(!CreateProcessW(exe,command,nullptr,nullptr,FALSE,CREATE_NEW_CONSOLE | CREATE_UNICODE_ENVIRONMENT,
                     env,cwd,&si,&pi)) return 0;
  CloseHandle(pi.hThread); CloseHandle(pi.hProcess); return 1;
}
