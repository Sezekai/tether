using System.Diagnostics;

namespace Tether.Agent;

/// <summary>Running programs: which program file each one is, and how much CPU and memory it uses.</summary>
public static class Procs
{
    static readonly object Gate = new();
    static readonly Dictionary<int, (string Name, string? Path)> PathCache = new();
    static readonly Dictionary<int, (TimeSpan Cpu, long Ticks)> CpuPrev = new();

    public sealed record Info(int Pid, string Name, string? Path, long WorkingSet, int SessionId);

    /// <summary>Every running process with its program path (paths are cached per process).</summary>
    public static List<Info> Snapshot()
    {
        var list = new List<Info>();
        Process[] all;
        try { all = Process.GetProcesses(); } catch { return list; }
        lock (Gate)
        {
            var alive = new HashSet<int>();
            foreach (var p in all)
            {
                try
                {
                    int pid = p.Id;
                    alive.Add(pid);
                    string name = p.ProcessName;
                    string? path;
                    if (PathCache.TryGetValue(pid, out var c) && c.Name == name) path = c.Path;
                    else
                    {
                        path = pid <= 4 ? null : Native.ProcessPath(pid);
                        PathCache[pid] = (name, path);
                    }
                    long ws = 0;
                    try { ws = p.WorkingSet64; } catch { }
                    int session = 0;
                    try { session = p.SessionId; } catch { }
                    list.Add(new Info(pid, name, path, ws, session));
                }
                catch { }
                finally { p.Dispose(); }
            }
            foreach (var dead in PathCache.Keys.Where(k => !alive.Contains(k)).ToList()) PathCache.Remove(dead);
            foreach (var dead in CpuPrev.Keys.Where(k => !alive.Contains(k)).ToList()) CpuPrev.Remove(dead);
        }
        return list;
    }

    /// <summary>CPU use since the last time this process was measured, as % of the whole CPU.</summary>
    public static double CpuPercent(int pid)
    {
        try
        {
            using var p = Process.GetProcessById(pid);
            var cpu = p.TotalProcessorTime;
            var now = Stopwatch.GetTimestamp();
            lock (Gate)
            {
                double pct = 0;
                if (CpuPrev.TryGetValue(pid, out var prev))
                {
                    var wall = (now - prev.Ticks) / (double)Stopwatch.Frequency;
                    if (wall > 0.2) pct = (cpu - prev.Cpu).TotalSeconds / wall / Environment.ProcessorCount * 100.0;
                    else return Last.GetValueOrDefault(pid);
                }
                CpuPrev[pid] = (cpu, now);
                pct = Math.Clamp(pct, 0, 100);
                Last[pid] = pct;
                return pct;
            }
        }
        catch { return 0; }
    }

    static readonly Dictionary<int, double> Last = new();

    static readonly HashSet<string> ProtectedNames = new(StringComparer.OrdinalIgnoreCase)
    {
        "System", "Idle", "Registry", "Memory Compression", "smss", "csrss", "wininit", "winlogon", "services", "lsass",
        "svchost", "dwm", "fontdrvhost", "explorer", "sihost", "ctfmon", "LsaIso", "spoolsv", "SecurityHealthService",
        "MsMpEng", "audiodg", "conhost", "RuntimeBroker", "StartMenuExperienceHost", "ShellExperienceHost", "SearchHost",
        "TextInputHost", "dllhost", "taskhostw", "WUDFHost", "Secure System", "vmmem", "vmmemWSL", "WmiPrvSE",
    };

    /// <summary>Windows' own processes and Tether itself can't be ended from the phone.</summary>
    public static bool IsProtected(Info p) =>
        p.Pid <= 4 || p.SessionId == 0 || p.Pid == Environment.ProcessId || ProtectedNames.Contains(p.Name) || p.Path == null;
}
