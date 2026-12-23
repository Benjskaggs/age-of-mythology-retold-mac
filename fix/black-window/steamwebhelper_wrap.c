// Stand-in for Steam's steamwebhelper.exe under Wine on macOS.
// Runs the real program (..\cef.real\steamwebhelper.exe) with the same arguments plus
// --in-process-gpu: a separate GPU process cannot draw into another process's window here,
// which leaves every Steam window black. No Steam file's content is changed.
#include <windows.h>
#include <wchar.h>

int WINAPI wWinMain(HINSTANCE a, HINSTANCE b, LPWSTR c, int d)
{
    static WCHAR dir[2048], exe[2200], cmd[32768];
    GetModuleFileNameW(NULL, dir, 2048);
    for (int i = 0; i < 2; i++) { WCHAR *s = wcsrchr(dir, L'\\'); if (!s) return 90; *s = 0; }
    wcscpy(exe, dir); wcscat(exe, L"\\cef.real\\steamwebhelper.exe");

    const WCHAR *p = GetCommandLineW();                    // skip our own name
    if (*p == L'"') { p++; while (*p && *p != L'"') p++; if (*p) p++; }
    else while (*p && *p != L' ') p++;
    if (wcslen(exe) + wcslen(p) + 32 > 32767) return 91;
    wcscpy(cmd, L"\""); wcscat(cmd, exe); wcscat(cmd, L"\""); wcscat(cmd, p);
    if (!wcsstr(p, L"--type=")) wcscat(cmd, L" --in-process-gpu");

    // if Steam kills this process, the real one goes too
    HANDLE job = CreateJobObjectW(NULL, NULL);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION li = {0};
    li.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (job) SetInformationJobObject(job, JobObjectExtendedLimitInformation, &li, sizeof li);

    STARTUPINFOW si; PROCESS_INFORMATION pi;
    GetStartupInfoW(&si);
    if (!CreateProcessW(exe, cmd, NULL, NULL, TRUE, CREATE_SUSPENDED, NULL, NULL, &si, &pi)) return 92;
    if (job) AssignProcessToJobObject(job, pi.hProcess);
    ResumeThread(pi.hThread);
    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD code = 0; GetExitCodeProcess(pi.hProcess, &code);
    return (int)code;
}
