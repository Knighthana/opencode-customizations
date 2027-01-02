// msys-bash: single-process wrapper configured as OpenCode's `shell`.
//
// OpenCode launches the configured shell through several paths (the agent
// shell tool, command interpolation and the built-in persistent terminal).
// This wrapper prepares the MSYS2 environment once and starts the real bash
// with the caller's arguments, stdin/stdout/stderr and console.
//
// OpenCode's Windows process kill path uses `taskkill /pid <pid> /T /F`
// (Bun's Windows kill branch), which terminates the bash child tree when
// OpenCode aborts a shell call. No extra watcher/Job process is needed here.
//
// Built by install.ps1 with the .NET Framework compiler that ships with Windows.
// This is the AnyCPU fallback when no MSYS2 compiler is available; the PATH
// normalization/de-duplication rules mirror msys-bash.c.
// Reads msys-bash-<hash>.conf next to the executable:
//   bash=<path to msys2 usr/bin/bash.exe>
//   msystem=UCRT64
//   extra_path=<path>   (optional, repeatable)
// `--msys-bash-info` prints the SemVer contract without reading config.

using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

internal static class MsysBashWrapper
{
    private const string WrapperVersion = "1.1.0";

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct STARTUPINFO
    {
        public int cb;
        public string lpReserved;
        public string lpDesktop;
        public string lpTitle;
        public int dwX;
        public int dwY;
        public int dwXSize;
        public int dwYSize;
        public int dwXCountChars;
        public int dwYCountChars;
        public int dwFillAttribute;
        public int dwFlags;
        public short wShowWindow;
        public short cbReserved2;
        public IntPtr lpReserved2;
        public IntPtr hStdInput;
        public IntPtr hStdOutput;
        public IntPtr hStdError;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PROCESS_INFORMATION
    {
        public IntPtr hProcess;
        public IntPtr hThread;
        public int dwProcessId;
        public int dwThreadId;
    }

    private const uint STARTF_USESTDHANDLES = 0x00000100;
    private const int STD_INPUT_HANDLE = -10;
    private const int STD_OUTPUT_HANDLE = -11;
    private const int STD_ERROR_HANDLE = -12;
    private const uint DUPLICATE_SAME_ACCESS = 0x00000002;
    private const uint INFINITE = 0xFFFFFFFF;

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr GetStdHandle(int nStdHandle);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr GetCurrentProcess();

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool DuplicateHandle(
        IntPtr hSourceProcessHandle,
        IntPtr hSourceHandle,
        IntPtr hTargetProcessHandle,
        out IntPtr lpTargetHandle,
        uint dwDesiredAccess,
        bool bInheritHandle,
        uint dwOptions);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CreateProcessW(
        string lpApplicationName,
        StringBuilder lpCommandLine,
        IntPtr lpProcessAttributes,
        IntPtr lpThreadAttributes,
        bool bInheritHandles,
        uint dwCreationFlags,
        IntPtr lpEnvironment,
        string lpCurrentDirectory,
        ref STARTUPINFO lpStartupInfo,
        out PROCESS_INFORMATION lpProcessInformation);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint WaitForSingleObject(IntPtr hHandle, uint dwMilliseconds);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetExitCodeProcess(IntPtr hProcess, out uint lpExitCode);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr hObject);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint GetFileType(IntPtr hFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint GetConsoleCP();

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint GetConsoleOutputCP();

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetConsoleCP(uint wCodePageID);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetConsoleOutputCP(uint wCodePageID);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint GetConsoleProcessList(uint[] lpdwProcessList, uint dwProcessCount);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint GetCurrentProcessId();

    private static int Main(string[] args)
    {
        if (args.Length == 1 && args[0] == "--msys-bash-info")
        {
            Console.Out.Write("version=" + WrapperVersion + "\n");
            return 0;
        }

        // Keep the wrapper alive while bash handles Ctrl+C/Ctrl+Break itself.
        Console.CancelKeyPress += delegate(object sender, ConsoleCancelEventArgs e)
        {
            e.Cancel = true;
        };

        string exePath = System.Reflection.Assembly.GetExecutingAssembly().Location;
        string configPath = Path.ChangeExtension(exePath, ".conf");
        string bashPath = null;
        string msystem = null;
        List<string> extraPaths = new List<string>();
        try
        {
            if (!File.Exists(configPath))
            {
                Console.Error.WriteLine("[msys-bash] missing config: " + configPath);
                return 1;
            }
            foreach (string rawLine in File.ReadAllLines(configPath))
            {
                string line = rawLine.Trim();
                if (line.Length == 0 || line.StartsWith("#")) continue;
                int eq = line.IndexOf('=');
                if (eq <= 0) continue;
                string key = line.Substring(0, eq).Trim().ToLowerInvariant();
                string value = line.Substring(eq + 1).Trim();
                if (key == "bash") bashPath = value;
                else if (key == "msystem") msystem = value.ToUpperInvariant();
                else if (key == "extra_path" && value.Length > 0) extraPaths.Add(value);
            }
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine("[msys-bash] could not read config: " + ex.Message);
            return 1;
        }

        if (string.IsNullOrEmpty(bashPath) || string.IsNullOrEmpty(msystem))
        {
            Console.Error.WriteLine("[msys-bash] config must define bash and msystem: " + configPath);
            return 1;
        }

        string prefix = MsystemPrefix(msystem);
        StringBuilder pathBuilder = new StringBuilder();
        HashSet<string> seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        AppendPath(pathBuilder, seen, prefix.Length > 0 ? prefix + "/bin" : null);
        AppendPath(pathBuilder, seen, "/usr/local/bin");
        AppendPath(pathBuilder, seen, "/usr/bin");
        AppendPath(pathBuilder, seen, "/bin");

        foreach (string rawExtra in extraPaths)
        {
            string extra = NormalizePathEntry(rawExtra);
            if (extra.Length == 0) continue;
            AppendPath(pathBuilder, seen, WindowsPathToMsys(extra));
        }

        string inheritedPath = Environment.GetEnvironmentVariable("PATH") ?? "";
        foreach (string rawEntry in inheritedPath.Split(';'))
        {
            string entry = NormalizePathEntry(rawEntry);
            if (entry.Length == 0) continue;
            AppendPath(pathBuilder, seen, WindowsPathToMsys(entry));
        }

        Environment.SetEnvironmentVariable("MSYSTEM", msystem);
        Environment.SetEnvironmentVariable("CHERE_INVOKING", "1");
        Environment.SetEnvironmentVariable("PATH", pathBuilder.ToString());
        SetEnvDefault("PYTHONUTF8", "1");
        SetEnvDefault("PYTHONIOENCODING", "utf-8");
        SetEnvDefault("LANG", "C.UTF-8");

        string bashWin = bashPath.Replace('/', '\\');
        string commandLine = QuoteArgument(bashWin);
        for (int i = 0; i < args.Length; i++)
        {
            commandLine += " " + QuoteArgument(args[i]);
        }

        STARTUPINFO si = new STARTUPINFO();
        si.cb = Marshal.SizeOf(typeof(STARTUPINFO));
        IntPtr dupIn = IntPtr.Zero, dupOut = IntPtr.Zero, dupErr = IntPtr.Zero;
        bool haveIn = DuplicateStdHandle(STD_INPUT_HANDLE, out dupIn);
        bool haveOut = DuplicateStdHandle(STD_OUTPUT_HANDLE, out dupOut);
        bool haveErr = DuplicateStdHandle(STD_ERROR_HANDLE, out dupErr);
        if (haveIn || haveOut || haveErr)
        {
            si.dwFlags |= (int)STARTF_USESTDHANDLES;
            si.hStdInput = haveIn ? dupIn : IntPtr.Zero;
            si.hStdOutput = haveOut ? dupOut : IntPtr.Zero;
            si.hStdError = haveErr ? dupErr : IntPtr.Zero;
        }

        uint previousInputCp = 0;
        uint previousOutputCp = 0;
        bool changedInputCp = false;
        bool changedOutputCp = false;
        bool exclusiveConsole = false;
        if (GetConsoleOutputCP() != 0 || GetConsoleCP() != 0)
        {
            uint[] consolePids = new uint[2];
            uint consoleCount = GetConsoleProcessList(consolePids, 2);
            exclusiveConsole = consoleCount == 1 && consolePids[0] == GetCurrentProcessId();
            if (exclusiveConsole || (IsConsoleHandle(STD_INPUT_HANDLE) && IsConsoleHandle(STD_OUTPUT_HANDLE)))
            {
                previousOutputCp = GetConsoleOutputCP();
                if (previousOutputCp != 0 && previousOutputCp != 65001)
                {
                    changedOutputCp = SetConsoleOutputCP(65001);
                }
                previousInputCp = GetConsoleCP();
                if (previousInputCp != 0 && previousInputCp != 65001)
                {
                    changedInputCp = SetConsoleCP(65001);
                }
            }
        }

        PROCESS_INFORMATION pi;
        StringBuilder mutableCommandLine = new StringBuilder(commandLine);
        bool started = CreateProcessW(bashWin, mutableCommandLine, IntPtr.Zero, IntPtr.Zero, true,
                0, IntPtr.Zero, null, ref si, out pi);
        int startError = Marshal.GetLastWin32Error();
        if (haveIn) CloseHandle(dupIn);
        if (haveOut) CloseHandle(dupOut);
        if (haveErr) CloseHandle(dupErr);
        if (!started)
        {
            Console.Error.WriteLine("[msys-bash] could not start " + bashPath + " (Win32 error " + startError + ")");
            RestoreConsoleCodePages(previousInputCp, previousOutputCp, changedInputCp, changedOutputCp, exclusiveConsole);
            return 1;
        }

        CloseHandle(pi.hThread);
        WaitForSingleObject(pi.hProcess, INFINITE);
        uint exitCode;
        if (!GetExitCodeProcess(pi.hProcess, out exitCode)) exitCode = 1;
        CloseHandle(pi.hProcess);
        RestoreConsoleCodePages(previousInputCp, previousOutputCp, changedInputCp, changedOutputCp, exclusiveConsole);
        return unchecked((int)exitCode);
    }

    private static bool IsConsoleHandle(int which)
    {
        IntPtr handle = GetStdHandle(which);
        if (handle == IntPtr.Zero || handle == new IntPtr(-1)) return false;
        if (GetFileType(handle) != 2) return false;
        uint mode;
        return GetConsoleMode(handle, out mode);
    }

    private static void SetEnvDefault(string name, string value)
    {
        if (string.IsNullOrEmpty(Environment.GetEnvironmentVariable(name)))
        {
            Environment.SetEnvironmentVariable(name, value);
        }
    }

    private static void RestoreConsoleCodePages(uint previousInputCp, uint previousOutputCp, bool changedInputCp, bool changedOutputCp, bool exclusiveConsole)
    {
        if (exclusiveConsole) return;
        if (changedOutputCp && GetConsoleOutputCP() == 65001) SetConsoleOutputCP(previousOutputCp);
        if (changedInputCp && GetConsoleCP() == 65001) SetConsoleCP(previousInputCp);
    }

    private static string NormalizePathEntry(string raw)
    {
        string entry = (raw ?? "").Trim();
        while (entry.Length > 0 && entry[0] == '"') entry = entry.Substring(1).TrimStart();
        while (entry.Length > 0 && entry[entry.Length - 1] == '"') entry = entry.Substring(0, entry.Length - 1).TrimEnd();
        return entry;
    }

    private static bool DuplicateStdHandle(int which, out IntPtr duplicate)
    {
        duplicate = IntPtr.Zero;
        IntPtr source = GetStdHandle(which);
        if (source == IntPtr.Zero || source == new IntPtr(-1)) return false;
        return DuplicateHandle(GetCurrentProcess(), source, GetCurrentProcess(),
            out duplicate, 0, true, DUPLICATE_SAME_ACCESS);
    }

    private static string MsystemPrefix(string msystem)
    {
        switch (msystem)
        {
            case "UCRT64": return "/ucrt64";
            case "MINGW64": return "/mingw64";
            case "MINGW32": return "/mingw32";
            case "CLANG64": return "/clang64";
            case "CLANG32": return "/clang32";
            case "CLANGARM64": return "/clangarm64";
            case "MSYS": return "";
            default:
                Console.Error.WriteLine("[msys-bash] unsupported MSYSTEM in config: " + msystem);
                Environment.Exit(1);
                return "";
        }
    }

    private static void AppendPath(StringBuilder builder, HashSet<string> seen, string entry)
    {
        if (string.IsNullOrEmpty(entry)) return;
        if (!seen.Add(entry)) return;
        if (builder.Length > 0) builder.Append(':');
        builder.Append(entry);
    }

    private static string WindowsPathToMsys(string path)
    {
        string normalized = path.Replace('\\', '/');
        if (normalized.StartsWith("//?/"))
        {
            normalized = normalized.Substring(4);
            if (normalized.StartsWith("UNC/", StringComparison.OrdinalIgnoreCase))
            {
                normalized = "//" + normalized.Substring(4);
            }
        }
        if (normalized.Length >= 2 && normalized[1] == ':' && char.IsLetter(normalized[0]))
        {
            string rest = normalized.Substring(2);
            if (!rest.StartsWith("/")) rest = "/" + rest;
            return "/" + char.ToLowerInvariant(normalized[0]) + rest;
        }
        if (normalized.StartsWith("//")) return normalized;
        return normalized;
    }

    private static string QuoteArgument(string value)
    {
        if (value == null) return "\"\"";
        if (value.Length > 0 && value.IndexOfAny(new char[] { ' ', '\t', '\n', '\v', '"' }) < 0)
        {
            return value;
        }
        StringBuilder builder = new StringBuilder();
        builder.Append('"');
        int backslashes = 0;
        foreach (char ch in value.ToCharArray())
        {
            if (ch == '\\')
            {
                backslashes++;
                continue;
            }
            if (ch == '"')
            {
                builder.Append('\\', backslashes * 2 + 1);
                builder.Append('"');
                backslashes = 0;
                continue;
            }
            if (backslashes > 0)
            {
                builder.Append('\\', backslashes);
                backslashes = 0;
            }
            builder.Append(ch);
        }
        if (backslashes > 0) builder.Append('\\', backslashes * 2);
        builder.Append('"');
        return builder.ToString();
    }
}
