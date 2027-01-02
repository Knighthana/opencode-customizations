/*
 * msys-bash: native Windows wrapper configured as OpenCode's `shell`.
 *
 * Reads <exe-name>.conf next to itself (bash=..., msystem=..., optional
 * repeatable extra_path=...), prepares the MSYS2 environment and starts the
 * real bash with the caller's arguments. Only depends on Windows system DLLs.
 *
 * PATH contract (shared with msys-bash.cs):
 *   - strip surrounding whitespace and quotes from each entry;
 *   - convert Windows drive/UNC paths to MSYS POSIX paths;
 *   - unwrap \\?\ and \\?\UNC\ extended prefixes;
 *   - order: toolchain dirs, configured extra_path entries, inherited PATH;
 *   - drop case-insensitive duplicates.
 *
 * Reserved query: `msys-bash.exe --msys-bash-info` prints version before
 * reading config; it never launches bash or probes compatibility by running
 * a shell.
 */

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <io.h>
#include <fcntl.h>
#include <process.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#include <wctype.h>

#define MSYS_BASH_VERSION "1.1.0"

static BOOL WINAPI CtrlHandler(DWORD ctrlType)
{
    if (ctrlType == CTRL_C_EVENT || ctrlType == CTRL_BREAK_EVENT) return TRUE;
    return FALSE;
}

static void WriteFd(HANDLE handle, const char *text)
{
    DWORD written = 0;
    if (handle == NULL || handle == INVALID_HANDLE_VALUE) return;
    WriteFile(handle, text, (DWORD)strlen(text), &written, NULL);
}

static void WriteErrW(const wchar_t *text)
{
    int need = WideCharToMultiByte(CP_UTF8, 0, text, -1, NULL, 0, NULL, NULL);
    if (need <= 0) return;
    char *buffer = (char *)malloc((size_t)need);
    if (!buffer) return;
    WideCharToMultiByte(CP_UTF8, 0, text, -1, buffer, need, NULL, NULL);
    WriteFd(GetStdHandle(STD_ERROR_HANDLE), buffer);
    free(buffer);
}

static wchar_t *DupW(const wchar_t *s)
{
    size_t len = wcslen(s);
    wchar_t *copy = (wchar_t *)malloc((len + 1) * sizeof(wchar_t));
    if (copy) memcpy(copy, s, (len + 1) * sizeof(wchar_t));
    return copy;
}

static int IsSpaceW(wchar_t ch)
{
    return ch == L' ' || ch == L'\t' || ch == L'\r' || ch == L'\n' || ch == 0xFEFF;
}

static wchar_t *TrimDup(const wchar_t *start, size_t length)
{
    size_t begin = 0, end = length;
    while (begin < end && IsSpaceW(start[begin])) begin++;
    while (end > begin && IsSpaceW(start[end - 1])) end--;
    wchar_t *result = (wchar_t *)malloc((end - begin + 1) * sizeof(wchar_t));
    if (!result) return NULL;
    memcpy(result, start + begin, (end - begin) * sizeof(wchar_t));
    result[end - begin] = L'\0';
    return result;
}

static wchar_t *GetConfPath(void)
{
    wchar_t exePath[32768];
    DWORD len = GetModuleFileNameW(NULL, exePath, (DWORD)(sizeof(exePath) / sizeof(exePath[0])));
    if (len == 0 || len >= (DWORD)(sizeof(exePath) / sizeof(exePath[0]))) return NULL;
    wchar_t *dot = wcsrchr(exePath, L'.');
    wchar_t *slash = wcsrchr(exePath, L'\\');
    wchar_t *slash2 = wcsrchr(exePath, L'/');
    if (slash2 && (!slash || slash2 > slash)) slash = slash2;
    if (dot && slash && dot > slash) {
        wcscpy(dot, L".conf");
    }
    else {
        if (len + 6 >= (DWORD)(sizeof(exePath) / sizeof(exePath[0]))) return NULL;
        wcscat(exePath, L".conf");
    }
    return DupW(exePath);
}

typedef struct {
    wchar_t **items;
    size_t count;
    size_t capacity;
} SegmentList;

static void FreeSegments(SegmentList *segments)
{
    for (size_t i = 0; i < segments->count; i++) free(segments->items[i]);
    free(segments->items);
    segments->items = NULL;
    segments->count = 0;
    segments->capacity = 0;
}

static int AppendSegment(SegmentList *segments, const wchar_t *value)
{
    if (segments->count == segments->capacity) {
        size_t next = segments->capacity ? segments->capacity * 2 : 4;
        wchar_t **grown = (wchar_t **)realloc(segments->items, next * sizeof(wchar_t *));
        if (!grown) return 0;
        segments->items = grown;
        segments->capacity = next;
    }
    wchar_t *copy = DupW(value);
    if (!copy) return 0;
    segments->items[segments->count++] = copy;
    return 1;
}

static int ReadConfig(const wchar_t *confPath, wchar_t **bashOut, wchar_t **msystemOut, SegmentList *extraPathsOut)
{
    HANDLE file = CreateFileW(confPath, GENERIC_READ,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
        NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (file == INVALID_HANDLE_VALUE) return 0;
    LARGE_INTEGER size;
    if (!GetFileSizeEx(file, &size) || size.QuadPart <= 0 || size.QuadPart > 1024 * 1024) {
        CloseHandle(file);
        return 0;
    }
    DWORD byteCount = (DWORD)size.QuadPart;
    char *bytes = (char *)malloc((size_t)byteCount + 1);
    if (!bytes) {
        CloseHandle(file);
        return 0;
    }
    DWORD read = 0;
    BOOL ok = ReadFile(file, bytes, byteCount, &read, NULL);
    CloseHandle(file);
    if (!ok) {
        free(bytes);
        return 0;
    }
    bytes[read] = '\0';

    int wideLen = MultiByteToWideChar(CP_UTF8, 0, bytes, (int)read, NULL, 0);
    if (wideLen <= 0) {
        free(bytes);
        return 0;
    }
    wchar_t *text = (wchar_t *)malloc(((size_t)wideLen + 1) * sizeof(wchar_t));
    if (!text) {
        free(bytes);
        return 0;
    }
    MultiByteToWideChar(CP_UTF8, 0, bytes, (int)read, text, wideLen);
    text[wideLen] = L'\0';
    free(bytes);

    int parsed = 1;
    wchar_t *line = text;
    while (line && *line) {
        wchar_t *next = wcschr(line, L'\n');
        if (next) *next = L'\0';
        wchar_t *trimmed = TrimDup(line, wcslen(line));
        if (trimmed) {
            if (trimmed[0] != L'\0' && trimmed[0] != L'#') {
                wchar_t *eq = wcschr(trimmed, L'=');
                if (eq) {
                    *eq = L'\0';
                    wchar_t *key = TrimDup(trimmed, wcslen(trimmed));
                    wchar_t *value = TrimDup(eq + 1, wcslen(eq + 1));
                    if (key && value) {
                        if (_wcsicmp(key, L"bash") == 0 && !*bashOut) *bashOut = DupW(value);
                        else if (_wcsicmp(key, L"msystem") == 0 && !*msystemOut) {
                            wchar_t *upper = DupW(value);
                            if (upper) {
                                for (wchar_t *p = upper; *p; p++) *p = (wchar_t)towupper(*p);
                                *msystemOut = upper;
                            }
                        }
                        else if (_wcsicmp(key, L"extra_path") == 0 && *value) {
                            if (!AppendSegment(extraPathsOut, value)) parsed = 0;
                        }
                    }
                    free(key);
                    free(value);
                }
            }
            free(trimmed);
        }
        line = next ? next + 1 : NULL;
    }
    free(text);
    return (parsed && *bashOut != NULL && *msystemOut != NULL);
}

static const wchar_t *MsystemPrefix(const wchar_t *msystem)
{
    if (_wcsicmp(msystem, L"UCRT64") == 0) return L"/ucrt64";
    if (_wcsicmp(msystem, L"MINGW64") == 0) return L"/mingw64";
    if (_wcsicmp(msystem, L"MINGW32") == 0) return L"/mingw32";
    if (_wcsicmp(msystem, L"CLANG64") == 0) return L"/clang64";
    if (_wcsicmp(msystem, L"CLANG32") == 0) return L"/clang32";
    if (_wcsicmp(msystem, L"CLANGARM64") == 0) return L"/clangarm64";
    if (_wcsicmp(msystem, L"MSYS") == 0) return L"";
    return NULL;
}

typedef struct {
    wchar_t *data;
    size_t length;
    size_t capacity;
} WideBuffer;

static int BufferAppendN(WideBuffer *buffer, const wchar_t *text, size_t length)
{
    if (buffer->length + length + 1 > buffer->capacity) {
        size_t next = buffer->capacity ? buffer->capacity * 2 : 256;
        while (next < buffer->length + length + 1) next *= 2;
        wchar_t *grown = (wchar_t *)realloc(buffer->data, next * sizeof(wchar_t));
        if (!grown) return 0;
        buffer->data = grown;
        buffer->capacity = next;
    }
    memcpy(buffer->data + buffer->length, text, length * sizeof(wchar_t));
    buffer->length += length;
    buffer->data[buffer->length] = L'\0';
    return 1;
}

static int BufferAppend(WideBuffer *buffer, const wchar_t *text)
{
    return BufferAppendN(buffer, text, wcslen(text));
}

static int AppendPathUnique(WideBuffer *buffer, SegmentList *seen, const wchar_t *entry)
{
    if (!entry || !*entry) return 1;
    for (size_t i = 0; i < seen->count; i++) {
        if (_wcsicmp(seen->items[i], entry) == 0) return 1;
    }
    if (seen->count == seen->capacity) {
        size_t next = seen->capacity ? seen->capacity * 2 : 8;
        wchar_t **grown = (wchar_t **)realloc(seen->items, next * sizeof(wchar_t *));
        if (!grown) return 0;
        seen->items = grown;
        seen->capacity = next;
    }
    wchar_t *copy = DupW(entry);
    if (!copy) return 0;
    seen->items[seen->count++] = copy;
    if (buffer->length > 0 && !BufferAppendN(buffer, L":", 1)) return 0;
    return BufferAppend(buffer, entry);
}

static wchar_t *ConvertWindowsPathToMsys(const wchar_t *entry, size_t length)
{
    wchar_t *raw = TrimDup(entry, length);
    if (!raw) return NULL;
    size_t start = 0, end = wcslen(raw);
    for (;;) {
        int changed = 0;
        while (start < end && (raw[start] == L'"' || IsSpaceW(raw[start]))) { start++; changed = 1; }
        while (end > start && (raw[end - 1] == L'"' || IsSpaceW(raw[end - 1]))) { end--; changed = 1; }
        if (!changed) break;
    }
    if (start >= end) {
        free(raw);
        return DupW(L"");
    }
    size_t len = end - start;
    wchar_t *text = (wchar_t *)malloc((len + 1) * sizeof(wchar_t));
    if (!text) {
        free(raw);
        return NULL;
    }
    memcpy(text, raw + start, len * sizeof(wchar_t));
    text[len] = L'\0';
    free(raw);

    for (size_t i = 0; i < len; i++) {
        if (text[i] == L'\\') text[i] = L'/';
    }
    if (len >= 4 && text[0] == L'/' && text[1] == L'/' && text[2] == L'?' && text[3] == L'/') {
        if (len >= 8 && _wcsnicmp(text + 4, L"UNC/", 4) == 0) {
            size_t restLen = len - 8;
            wchar_t *unc = (wchar_t *)malloc((restLen + 3) * sizeof(wchar_t));
            if (!unc) { free(text); return NULL; }
            unc[0] = L'/';
            unc[1] = L'/';
            memcpy(unc + 2, text + 8, restLen * sizeof(wchar_t));
            unc[restLen + 2] = L'\0';
            free(text);
            text = unc;
            len = restLen + 2;
        }
        else {
            len -= 4;
            memmove(text, text + 4, (len + 1) * sizeof(wchar_t));
        }
    }

    wchar_t *result;
    if (len >= 2 && text[1] == L':' && iswalpha(text[0])) {
        result = (wchar_t *)malloc((len + 3) * sizeof(wchar_t));
        if (!result) { free(text); return NULL; }
        result[0] = L'/';
        result[1] = (wchar_t)towlower(text[0]);
        size_t out = 2;
        for (size_t i = 2; i < len; i++) result[out++] = text[i];
        if (out == 2) result[out++] = L'/';
        result[out] = L'\0';
    }
    else {
        result = DupW(text);
    }
    free(text);
    return result;
}

static wchar_t *BuildPath(const wchar_t *prefix, const SegmentList *extraPaths)
{
    WideBuffer buffer = { NULL, 0, 0 };
    SegmentList seen = { NULL, 0, 0 };
    if (prefix && *prefix) {
        size_t len = wcslen(prefix);
        wchar_t *dir = (wchar_t *)malloc((len + 8) * sizeof(wchar_t));
        if (!dir) return NULL;
        wcscpy(dir, prefix);
        wcscat(dir, L"/bin");
        int ok = AppendPathUnique(&buffer, &seen, dir);
        free(dir);
        if (!ok) { free(buffer.data); FreeSegments(&seen); return NULL; }
    }
    if (!AppendPathUnique(&buffer, &seen, L"/usr/local/bin") ||
        !AppendPathUnique(&buffer, &seen, L"/usr/bin") ||
        !AppendPathUnique(&buffer, &seen, L"/bin")) {
        free(buffer.data);
        FreeSegments(&seen);
        return NULL;
    }

    if (extraPaths) {
        for (size_t i = 0; i < extraPaths->count; i++) {
            wchar_t *converted = ConvertWindowsPathToMsys(extraPaths->items[i], wcslen(extraPaths->items[i]));
            if (!converted) {
                free(buffer.data);
                FreeSegments(&seen);
                return NULL;
            }
            if (*converted) {
                int ok = AppendPathUnique(&buffer, &seen, converted);
                free(converted);
                if (!ok) {
                    free(buffer.data);
                    FreeSegments(&seen);
                    return NULL;
                }
            }
            else {
                free(converted);
            }
        }
    }

    DWORD needed = GetEnvironmentVariableW(L"PATH", NULL, 0);
    if (needed > 0) {
        wchar_t *inherited = (wchar_t *)malloc((size_t)needed * sizeof(wchar_t));
        if (!inherited) { free(buffer.data); FreeSegments(&seen); return NULL; }
        DWORD got = GetEnvironmentVariableW(L"PATH", inherited, needed);
        if (got > 0 && got < needed) {
            wchar_t *p = inherited;
            while (*p) {
                wchar_t *semi = wcschr(p, L';');
                size_t len = semi ? (size_t)(semi - p) : wcslen(p);
                wchar_t *converted = ConvertWindowsPathToMsys(p, len);
                if (converted) {
                    if (*converted) {
                        int ok = AppendPathUnique(&buffer, &seen, converted);
                        free(converted);
                        if (!ok) { free(inherited); free(buffer.data); FreeSegments(&seen); return NULL; }
                    }
                    else {
                        free(converted);
                    }
                }
                if (!semi) break;
                p = semi + 1;
            }
        }
        free(inherited);
    }
    FreeSegments(&seen);
    return buffer.data;
}

static void SetEnvDefaultW(const wchar_t *name, const wchar_t *value)
{
    if (GetEnvironmentVariableW(name, NULL, 0) == 0) {
        SetEnvironmentVariableW(name, value);
    }
}

static void ReplaceSlashes(wchar_t *path)
{
    for (; *path; path++) {
        if (*path == L'/') *path = L'\\';
    }
}

static int QuoteArgumentW(WideBuffer *out, const wchar_t *value)
{
    int needQuote = (value == NULL || *value == L'\0');
    for (const wchar_t *p = value; p && *p; p++) {
        if (*p == L' ' || *p == L'\t' || *p == L'\n' || *p == L'\v' || *p == L'"') {
            needQuote = 1;
            break;
        }
    }
    if (!needQuote) return BufferAppend(out, value);
    if (!BufferAppendN(out, L"\"", 1)) return 0;
    size_t backslashes = 0;
    for (const wchar_t *p = value ? value : L""; *p; p++) {
        if (*p == L'\\') {
            backslashes++;
            continue;
        }
        if (*p == L'"') {
            for (size_t i = 0; i < backslashes * 2 + 1; i++) {
                if (!BufferAppendN(out, L"\\", 1)) return 0;
            }
            if (!BufferAppendN(out, L"\"", 1)) return 0;
            backslashes = 0;
            continue;
        }
        if (backslashes > 0) {
            for (size_t i = 0; i < backslashes; i++) {
                if (!BufferAppendN(out, L"\\", 1)) return 0;
            }
            backslashes = 0;
        }
        if (!BufferAppendN(out, p, 1)) return 0;
    }
    if (backslashes > 0) {
        for (size_t i = 0; i < backslashes * 2; i++) {
            if (!BufferAppendN(out, L"\\", 1)) return 0;
        }
    }
    return BufferAppendN(out, L"\"", 1);
}

static int IsConsoleHandle(DWORD which)
{
    HANDLE handle = GetStdHandle(which);
    if (handle == NULL || handle == INVALID_HANDLE_VALUE) return 0;
    if (GetFileType(handle) != FILE_TYPE_CHAR) return 0;
    DWORD mode = 0;
    return GetConsoleMode(handle, &mode) != 0;
}

static int IsExclusiveConsole(void)
{
    DWORD pids[2] = { 0, 0 };
    DWORD count = GetConsoleProcessList(pids, 2);
    return count == 1 && pids[0] == GetCurrentProcessId();
}

static HANDLE DuplicateStd(DWORD which)
{
    HANDLE source = GetStdHandle(which);
    if (source == NULL || source == INVALID_HANDLE_VALUE) return NULL;
    HANDLE duplicate = NULL;
    if (!DuplicateHandle(GetCurrentProcess(), source, GetCurrentProcess(), &duplicate,
            0, TRUE, DUPLICATE_SAME_ACCESS)) {
        return NULL;
    }
    return duplicate;
}

int wmain(int argc, wchar_t **argv)
{
    if (argc == 2 && wcscmp(argv[1], L"--msys-bash-info") == 0) {
        char info[64];
        sprintf(info, "version=%s\n", MSYS_BASH_VERSION);
        WriteFd(GetStdHandle(STD_OUTPUT_HANDLE), info);
        return 0;
    }

    SetConsoleCtrlHandler(CtrlHandler, TRUE);

    wchar_t *confPath = GetConfPath();
    if (!confPath) {
        WriteErrW(L"[msys-bash] could not determine config path\n");
        return 1;
    }
    wchar_t *bashPath = NULL;
    wchar_t *msystem = NULL;
    SegmentList extraPaths = { NULL, 0, 0 };
    if (!ReadConfig(confPath, &bashPath, &msystem, &extraPaths)) {
        wchar_t message[32768];
        _snwprintf(message, 32767, L"[msys-bash] missing or invalid config: %ls\n", confPath);
        WriteErrW(message);
        FreeSegments(&extraPaths);
        free(confPath);
        return 1;
    }
    free(confPath);

    const wchar_t *prefix = MsystemPrefix(msystem);
    if (!prefix) {
        wchar_t message[256];
        _snwprintf(message, 255, L"[msys-bash] unsupported MSYSTEM: %ls\n", msystem);
        WriteErrW(message);
        FreeSegments(&extraPaths);
        free(bashPath);
        free(msystem);
        return 1;
    }

    wchar_t *path = BuildPath(prefix, &extraPaths);
    FreeSegments(&extraPaths);
    if (!path) {
        WriteErrW(L"[msys-bash] could not build PATH\n");
        free(bashPath);
        free(msystem);
        return 1;
    }
    SetEnvironmentVariableW(L"MSYSTEM", msystem);
    SetEnvironmentVariableW(L"CHERE_INVOKING", L"1");
    SetEnvironmentVariableW(L"PATH", path);
    SetEnvDefaultW(L"PYTHONUTF8", L"1");
    SetEnvDefaultW(L"PYTHONIOENCODING", L"utf-8");
    SetEnvDefaultW(L"LANG", L"C.UTF-8");
    free(path);
    free(msystem);

    ReplaceSlashes(bashPath);
    WideBuffer commandLine = { NULL, 0, 0 };
    if (!QuoteArgumentW(&commandLine, bashPath)) {
        WriteErrW(L"[msys-bash] out of memory\n");
        free(bashPath);
        return 1;
    }
    for (int i = 1; i < argc; i++) {
        if (!BufferAppendN(&commandLine, L" ", 1) || !QuoteArgumentW(&commandLine, argv[i])) {
            WriteErrW(L"[msys-bash] out of memory\n");
            free(commandLine.data);
            free(bashPath);
            return 1;
        }
    }

    STARTUPINFOW si;
    PROCESS_INFORMATION pi;
    ZeroMemory(&si, sizeof(si));
    ZeroMemory(&pi, sizeof(pi));
    si.cb = sizeof(si);
    HANDLE hIn = DuplicateStd(STD_INPUT_HANDLE);
    HANDLE hOut = DuplicateStd(STD_OUTPUT_HANDLE);
    HANDLE hErr = DuplicateStd(STD_ERROR_HANDLE);
    if (hIn || hOut || hErr) {
        si.dwFlags |= STARTF_USESTDHANDLES;
        si.hStdInput = hIn ? hIn : NULL;
        si.hStdOutput = hOut ? hOut : NULL;
        si.hStdError = hErr ? hErr : NULL;
    }

    UINT previousInputCp = 0;
    UINT previousOutputCp = 0;
    BOOL changedInputCp = FALSE;
    BOOL changedOutputCp = FALSE;
    BOOL exclusiveConsole = FALSE;
    if (GetConsoleOutputCP() != 0 || GetConsoleCP() != 0) {
        exclusiveConsole = IsExclusiveConsole();
        if (exclusiveConsole || (IsConsoleHandle(STD_INPUT_HANDLE) && IsConsoleHandle(STD_OUTPUT_HANDLE))) {
            previousOutputCp = GetConsoleOutputCP();
            if (previousOutputCp != 0 && previousOutputCp != CP_UTF8) {
                changedOutputCp = SetConsoleOutputCP(CP_UTF8) != 0;
            }
            previousInputCp = GetConsoleCP();
            if (previousInputCp != 0 && previousInputCp != CP_UTF8) {
                changedInputCp = SetConsoleCP(CP_UTF8) != 0;
            }
        }
    }

    BOOL started = CreateProcessW(bashPath, commandLine.data, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi);
    DWORD startError = started ? 0 : GetLastError();
    if (hIn) CloseHandle(hIn);
    if (hOut) CloseHandle(hOut);
    if (hErr) CloseHandle(hErr);
    free(commandLine.data);
    if (!started) {
        wchar_t message[32768];
        _snwprintf(message, 32767, L"[msys-bash] could not start %ls (Win32 error %lu)\n", bashPath, (unsigned long)startError);
        WriteErrW(message);
        if (!exclusiveConsole && changedOutputCp && GetConsoleOutputCP() == CP_UTF8) SetConsoleOutputCP(previousOutputCp);
        if (!exclusiveConsole && changedInputCp && GetConsoleCP() == CP_UTF8) SetConsoleCP(previousInputCp);
        free(bashPath);
        return 1;
    }

    CloseHandle(pi.hThread);
    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD exitCode = 1;
    GetExitCodeProcess(pi.hProcess, &exitCode);
    CloseHandle(pi.hProcess);
    if (!exclusiveConsole && changedOutputCp && GetConsoleOutputCP() == CP_UTF8) SetConsoleOutputCP(previousOutputCp);
    if (!exclusiveConsole && changedInputCp && GetConsoleCP() == CP_UTF8) SetConsoleCP(previousInputCp);
    free(bashPath);
    return (int)exitCode;
}
