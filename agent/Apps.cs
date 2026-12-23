using System.Diagnostics;
using System.Net.Sockets;

namespace Tether.Agent;

/// <summary>
/// Your apps: opening and closing them, telling when they're ready, closing them when
/// nothing has been connected for a while, and what they need from the PC (staying awake).
/// </summary>
public static class Apps
{
    sealed class Live
    {
        public List<int> Pids = new();
        public double Cpu, RamMb;
        public int Connections;
        public long? IdleSince;
        public bool OpenedByTether;
        // Opening
        public long? LaunchStart;
        public string Step = "";
        public bool LaunchFailed;
        public string LaunchMessage = "";
        public long LaunchDoneAt;
        // Closing
        public long? CloseStart;
        public string CloseMessage = "";
        public bool Ready;
    }

    static readonly object Gate = new();
    static readonly Dictionary<string, Live> State = new();
    static readonly Dictionary<string, byte[]> Icons = new();
    static Thread? _thread;
    static readonly AutoResetEvent Wake = new(false);

    static long Now => Environment.TickCount64;

    public static void Start()
    {
        _thread = new Thread(Loop) { IsBackground = true, Name = "apps" };
        _thread.Start();
    }

    /// <summary>Checks right away (used after opening or closing something).</summary>
    public static void Poke() => Wake.Set();

    static void Loop()
    {
        while (true)
        {
            try { Tick(); } catch (Exception ex) { Log.Warn($"Checking your apps failed: {ex.Message}"); }
            bool busy;
            lock (Gate) busy = State.Values.Any(s => s.LaunchStart != null || s.CloseStart != null);
            // Quick while something is happening or a phone is looking, slow otherwise.
            int wait = busy ? 700 : Awake.PhoneActive ? 2000 : 10000;
            Wake.WaitOne(wait);
        }
    }

    static Live LiveFor(string id)
    {
        if (!State.TryGetValue(id, out var s)) State[id] = s = new Live();
        return s;
    }

    /// <summary>A Microsoft Store app, opened by its app ID (shell:AppsFolder\…) rather than a file.</summary>
    public static bool IsPackaged(AppEntry a) => a.Path.StartsWith("shell:AppsFolder\\", StringComparison.OrdinalIgnoreCase);

    /// <summary>Whether the app's program is where Tether expects it.</summary>
    public static bool PathOk(AppEntry a) => IsPackaged(a) ? a.Exe.Length == 0 || File.Exists(a.Exe) : File.Exists(a.Path);

    static readonly Dictionary<string, long> HealTried = new();

    /// <summary>
    /// When an app's program has gone, looks for it in a newer version's folder (Claude moves on every
    /// update) and follows it there. Tries each app at most once a minute.
    /// </summary>
    static void HealMissing(List<AppEntry> apps, bool now = false)
    {
        foreach (var app in apps)
        {
            bool exeMissing = app.Exe.Length > 0 && !File.Exists(app.Exe);
            if (PathOk(app) && !exeMissing) continue;
            lock (Gate)
            {
                if (!now && HealTried.TryGetValue(app.Id, out var at) && Now - at < 60000) continue;
                HealTried[app.Id] = Now;
            }
            if (Heal(app)) lock (Gate) HealTried.Remove(app.Id);
        }
    }

    static bool Heal(AppEntry app)
    {
        string oldPath = app.Path, oldExe = app.Exe;
        if (IsPackaged(app))
        {
            var exe = Versioned.Heal(app.Exe) ?? StartMenuNow(() => StartMenu.Find(app.Path))?.Target;
            if (exe == null || !File.Exists(exe)) return false;
            app.Exe = exe;
        }
        else
        {
            if (!File.Exists(app.Path))
            {
                var moved = Versioned.Heal(app.Path);
                if (moved == null) return false;
                bool wasExe = app.Exe.Equals(app.Path, StringComparison.OrdinalIgnoreCase) || app.Exe.Length == 0;
                // A Microsoft Store app opens properly only by its app ID, not by running its file.
                var pk = moved.Contains("\\WindowsApps\\", StringComparison.OrdinalIgnoreCase) ? StartMenuNow(() => StartMenu.PackagedFor(moved)) : null;
                app.Path = pk?.Path ?? moved;
                if (wasExe) app.Exe = moved;
            }
            if (app.Exe.Length > 0 && !File.Exists(app.Exe))
            {
                var exe = Versioned.Heal(app.Exe);
                if (exe != null) app.Exe = exe;
            }
        }
        if (app.Path == oldPath && app.Exe == oldExe) return false;
        lock (Gate) Icons.Remove(app.Id);
        Config.SaveApps();
        Log.Info($"{app.Name} was updated and moved to a new folder; Tether now opens it from {(IsPackaged(app) ? app.Exe : app.Path)}.");
        return PathOk(app);
    }

    static StartMenuItem? StartMenuNow(Func<Task<StartMenuItem?>> f)
    {
        try { return f().GetAwaiter().GetResult(); } catch { return null; }
    }

    static void Tick()
    {
        var apps = Config.Apps.ToList();
        if (apps.Count == 0) return;
        HealMissing(apps);
        var procs = Procs.Snapshot();
        bool needConns = apps.Any(a => a.KeepAwake == "connected" || a.AutoCloseMinutes > 0 || a.Readiness == "port");
        var conns = needConns ? Native.RemoteConnectionsByPid() : new Dictionary<int, int>();

        lock (Gate)
        {
            foreach (var app in apps)
            {
                var s = LiveFor(app.Id);
                var exe = string.IsNullOrEmpty(app.Exe) ? null : app.Exe;
                // Same program in any version's folder counts (Claude moves on every update).
                var exeName = exe == null ? "" : Path.GetFileName(exe);
                var pids = exe == null ? new List<int>() : procs.Where(p => p.Path != null && Path.GetFileName(p.Path).Equals(exeName, StringComparison.OrdinalIgnoreCase) && Versioned.Same(p.Path, exe)).Select(p => p.Pid).ToList();
                bool wasRunning = s.Pids.Count > 0;
                s.Pids = pids;
                s.RamMb = procs.Where(p => pids.Contains(p.Pid)).Sum(p => p.WorkingSet) / 1048576.0;
                s.Cpu = Awake.PhoneActive || s.LaunchStart != null ? pids.Sum(Procs.CpuPercent) : 0;
                s.Connections = pids.Sum(p => conns.GetValueOrDefault(p));

                if (pids.Count == 0)
                {
                    if (wasRunning) Log.Info($"{app.Name} closed.");
                    s.OpenedByTether = false;
                    s.Ready = false;
                    s.IdleSince = null;
                    if (s.CloseStart != null) { s.CloseStart = null; s.CloseMessage = ""; }
                }

                // Opening: Starting → Opening → Ready
                if (s.LaunchStart is long started)
                {
                    long elapsed = Now - started;
                    if (pids.Count == 0)
                    {
                        s.Step = "Starting";
                        if (elapsed > 45000) FailLaunch(app, s, $"{app.Name} didn't start within 45 seconds. Its program may be missing or blocked; the log has details.");
                    }
                    else
                    {
                        s.Step = "Opening";
                        if (IsReady(app, pids))
                        {
                            s.Step = "Ready";
                            s.Ready = true;
                            s.LaunchStart = null;
                            s.LaunchDoneAt = Now;
                            s.LaunchMessage = $"Ready · took {Fmt(elapsed)}";
                            app.LaunchTimesMs.Add((int)elapsed);
                            if (app.LaunchTimesMs.Count > 5) app.LaunchTimesMs.RemoveAt(0);
                            Config.SaveApps();
                            Log.Info($"{app.Name} is ready (took {Fmt(elapsed)}).");
                        }
                        else if (elapsed > 120000)
                        {
                            FailLaunch(app, s, app.Readiness == "port"
                                ? $"{app.Name} is running, but its server didn't answer on port {app.Port} within 2 minutes."
                                : $"{app.Name} is running, but its window didn't appear within 2 minutes.");
                        }
                    }
                }
                else if (pids.Count > 0 && !s.Ready) s.Ready = IsReady(app, pids);

                // Closing
                if (s.CloseStart is long cs && pids.Count > 0 && Now - cs > 20000 && s.CloseMessage == "")
                    s.CloseMessage = $"{app.Name} hasn't closed yet. It may be asking something on the PC screen. You can force it to close.";

                // Auto-close when idle (only apps Tether opened)
                if (pids.Count > 0 && s.OpenedByTether && app.AutoCloseMinutes > 0 && s.LaunchStart == null && s.CloseStart == null)
                {
                    if (s.Connections > 0) s.IdleSince = null;
                    else
                    {
                        s.IdleSince ??= Now;
                        if (Now - s.IdleSince.Value > app.AutoCloseMinutes * 60000L)
                        {
                            Log.Info($"Closing {app.Name}: nothing has been connected to it for {app.AutoCloseMinutes} min.");
                            s.CloseStart = Now;
                            s.CloseMessage = "";
                            if (Windows.AskToClose(pids) == 0) Log.Warn($"{app.Name} has no window to close, so it was left open.");
                        }
                    }
                }
                else s.IdleSince = null;
            }
            foreach (var gone in State.Keys.Where(k => apps.All(a => a.Id != k)).ToList()) State.Remove(gone);
        }
    }

    static void FailLaunch(AppEntry app, Live s, string message)
    {
        s.LaunchStart = null;
        s.LaunchFailed = true;
        s.Step = "Failed";
        s.LaunchMessage = message;
        s.LaunchDoneAt = Now;
        Log.Warn(message);
    }

    static bool IsReady(AppEntry app, List<int> pids)
    {
        switch (app.Readiness)
        {
            case "port":
                if (app.Port <= 0) return true;
                try
                {
                    using var c = new TcpClient();
                    return c.ConnectAsync("127.0.0.1", app.Port).Wait(250) && c.Connected;
                }
                catch { return false; }
            case "process":
                return true;
            default:
                return Windows.MainWindows(pids).Count > 0;
        }
    }

    static string Fmt(long ms) => ms < 60000 ? $"{ms / 1000.0:0.#} s" : $"{ms / 60000} min {ms / 1000 % 60} s";

    /// <summary>What's keeping the PC awake because of apps ("" when nothing).</summary>
    public static string AwakeReason()
    {
        lock (Gate)
        {
            foreach (var app in Config.Apps)
            {
                if (!State.TryGetValue(app.Id, out var s)) continue;
                if (s.LaunchStart != null) return $"opening {app.Name}";
                if (s.Pids.Count == 0) continue;
                if (app.KeepAwake == "running") return $"{app.Name} is open";
                if (app.KeepAwake == "connected" && s.Connections > 0) return $"{app.Name} is in use";
            }
        }
        return "";
    }

    public static List<AppDto> List()
    {
        lock (Gate)
        {
            return Config.Apps.OrderBy(a => a.Order).Select(app =>
            {
                var s = LiveFor(app.Id);
                string state = s.LaunchStart != null ? "opening"
                    : s.CloseStart != null && s.Pids.Count > 0 ? "closing"
                    : s.Pids.Count == 0 ? "closed"
                    : s.Ready ? "ready" : "running";
                LaunchDto? launch = null;
                if (s.LaunchStart is long st)
                {
                    long el = Now - st, exp = Expected(app);
                    int pct = exp > 0 ? (int)Math.Min(99, el * 100 / exp) : Math.Min(99, s.Step == "Opening" ? 50 : 15);
                    launch = new LaunchDto(el, exp, s.Step, pct, "", false);
                }
                else if (s.LaunchDoneAt > 0 && Now - s.LaunchDoneAt < 15000)
                    launch = new LaunchDto(0, 0, s.LaunchFailed ? "Failed" : "Ready", s.LaunchFailed ? 0 : 100, s.LaunchMessage, s.LaunchFailed);
                double idle = s.IdleSince is long i ? (Now - i) / 60000.0 : 0;
                bool exeFound = PathOk(app);
                return new AppDto(app.Id, app.Name, app.Path, app.Args, app.Exe, app.Readiness, app.Port, app.KeepAwake,
                    app.AutoCloseMinutes, app.Order, state, s.Pids, Math.Round(s.Cpu, 1), Math.Round(s.RamMb, 1), s.OpenedByTether,
                    s.Connections, Math.Round(idle, 1), launch, s.CloseMessage, exeFound);
            }).ToList();
        }
    }

    static long Expected(AppEntry app) => app.LaunchTimesMs.Count == 0 ? 0 : (long)app.LaunchTimesMs.Average();

    public static (bool Ok, string Message) Open(string id)
    {
        var app = Config.Apps.FirstOrDefault(a => a.Id == id);
        if (app == null) return (false, "That app isn't in the list any more.");
        if (!PathOk(app)) HealMissing(new List<AppEntry> { app }, now: true);
        lock (Gate)
        {
            var s = LiveFor(id);
            if (s.Pids.Count > 0 && s.LaunchStart == null)
            {
                Windows.BringToFront(s.Pids[0]);
                return (true, $"{app.Name} is already open.");
            }
            if (s.LaunchStart != null) return (true, $"{app.Name} is already opening.");
            if (!PathOk(app))
                return (false, $"{app.Name}'s program wasn't found at {(IsPackaged(app) ? app.Exe : app.Path)}, and Tether couldn't find a newer copy. If it has moved, Apps → Found on this PC may have it.");
            try
            {
                var psi = IsPackaged(app)
                    ? new ProcessStartInfo("explorer.exe", "\"" + app.Path + "\"") { UseShellExecute = false }
                    : new ProcessStartInfo(app.Path)
                    {
                        UseShellExecute = true,
                        Arguments = app.Args,
                        WorkingDirectory = Path.GetDirectoryName(app.Path) ?? "",
                    };
                Process.Start(psi)?.Dispose();
                s.LaunchStart = Now;
                s.Step = "Starting";
                s.LaunchFailed = false;
                s.LaunchMessage = "";
                s.LaunchDoneAt = 0;
                s.OpenedByTether = true;
                s.CloseStart = null;
                s.CloseMessage = "";
                s.IdleSince = null;
                Log.Info($"Opening {app.Name}…");
            }
            catch (Exception ex)
            {
                Log.Warn($"{app.Name} couldn't be opened: {ex.Message}");
                return (false, $"{app.Name} couldn't be opened: {ex.Message}");
            }
        }
        Poke();
        return (true, $"Opening {app.Name}…");
    }

    public static (bool Ok, string Message) Close(string id, bool force)
    {
        var app = Config.Apps.FirstOrDefault(a => a.Id == id);
        if (app == null) return (false, "That app isn't in the list any more.");
        lock (Gate)
        {
            var s = LiveFor(id);
            if (s.Pids.Count == 0) return (true, $"{app.Name} is already closed.");
            s.LaunchStart = null;
            if (force)
            {
                int n = 0;
                foreach (var pid in s.Pids)
                {
                    try { using var p = Process.GetProcessById(pid); p.Kill(entireProcessTree: true); n++; } catch { }
                }
                Log.Info($"Forced {app.Name} to close.");
                s.CloseStart = Now;
                s.CloseMessage = "";
                Poke();
                return (n > 0, n > 0 ? $"Forced {app.Name} to close." : $"{app.Name} couldn't be forced to close.");
            }
            int wins = Windows.AskToClose(s.Pids);
            s.CloseStart = Now;
            if (wins == 0)
            {
                s.CloseMessage = $"{app.Name} has no window to close (it may be in the tray). You can force it to close.";
                return (false, s.CloseMessage);
            }
            s.CloseMessage = "";
            Log.Info($"Asked {app.Name} to close.");
        }
        Poke();
        return (true, $"Closing {app.Name}…");
    }

    public static async Task<(bool Ok, string Message, AppEntry? App)> Save(AppEditDto d, bool local)
    {
        var path = (d.Path ?? "").Trim().Trim('"');
        if (string.IsNullOrWhiteSpace(d.Name)) return (false, "Give the app a name.", null);
        bool packaged = path.StartsWith("shell:AppsFolder\\", StringComparison.OrdinalIgnoreCase);
        StartMenuItem? store = packaged ? await StartMenu.Find(path) : null;
        if (packaged && store == null) return (false, "That Microsoft Store app wasn't found in the Start menu.", null);
        if (!packaged && !File.Exists(path)) return (false, $"Nothing was found at {path}.", null);
        var ext = packaged ? "" : Path.GetExtension(path).ToLowerInvariant();
        if (!packaged && ext is not (".exe" or ".lnk")) return (false, "Choose a program (.exe) or a shortcut (.lnk).", null);

        AppEntry? existing = d.Id == null ? null : Config.Apps.FirstOrDefault(a => a.Id == d.Id);
        bool pathChanged = existing == null || !existing.Path.Equals(path, StringComparison.OrdinalIgnoreCase);
        if (!local && pathChanged && !await StartMenu.IsListed(path) && !Discover.IsFound(path))
            return (false, "From the phone you can add programs from the PC's Start menu or ones Tether found. To add any other program, use the Tether window on the PC.", null);

        string exe = (d.Exe ?? "").Trim();
        string args = d.Args ?? "";
        if (pathChanged || exe == "")
        {
            if (packaged) exe = store!.Target;
            else if (ext == ".exe")
            {
                exe = path;
                // A Microsoft Store app's file (WindowsApps\…) moves on every update and opens properly
                // only by its app ID, so keep the app ID instead.
                if (path.Contains("\\WindowsApps\\", StringComparison.OrdinalIgnoreCase) && await StartMenu.PackagedFor(path) is { } pk)
                    path = pk.Path;
            }
            else
            {
                // A shortcut keeps its own arguments; we only need the program it runs, to see when it's open.
                var (target, _) = await Shell.ReadShortcut(path);
                exe = target.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) ? target : "";
            }
        }
        var app = existing ?? new AppEntry { Order = Config.Apps.Count == 0 ? 0 : Config.Apps.Max(a => a.Order) + 1 };
        app.Name = d.Name.Trim();
        app.Path = path;
        app.Args = args;
        app.Exe = exe;
        app.Readiness = d.Readiness is "port" or "process" ? d.Readiness : "window";
        app.Port = Math.Clamp(d.Port, 0, 65535);
        app.KeepAwake = d.KeepAwake is "running" or "never" ? d.KeepAwake : "connected";
        app.AutoCloseMinutes = Math.Clamp(d.AutoCloseMinutes, 0, 1440);
        if (existing == null) Config.Apps.Add(app);
        if (pathChanged) lock (Gate) { Icons.Remove(app.Id); HealTried.Remove(app.Id); }
        Config.SaveApps();
        Log.Info(existing == null ? $"Added {app.Name} to your apps." : $"Changed {app.Name}'s settings.");
        Poke();
        return (true, existing == null ? $"Added {app.Name}." : "Saved.", app);
    }

    public static (bool Ok, string Message) Remove(string id)
    {
        var app = Config.Apps.FirstOrDefault(a => a.Id == id);
        if (app == null) return (false, "That app isn't in the list.");
        Config.Apps.Remove(app);
        Config.SaveApps();
        Log.Info($"Removed {app.Name} from your apps (the program itself wasn't touched).");
        return (true, $"Removed {app.Name} from the list. The program itself wasn't touched.");
    }

    public static void Reorder(List<string> ids)
    {
        for (int i = 0; i < ids.Count; i++)
        {
            var a = Config.Apps.FirstOrDefault(x => x.Id == ids[i]);
            if (a != null) a.Order = i;
        }
        Config.SaveApps();
    }

    public static async Task<byte[]?> Icon(string id)
    {
        lock (Gate) if (Icons.TryGetValue(id, out var cached)) return cached;
        var app = Config.Apps.FirstOrDefault(a => a.Id == id);
        if (app == null) return null;
        var source = app.Exe.Length > 0 && File.Exists(app.Exe) ? app.Exe : app.Path;
        if (!File.Exists(source)) return null;
        var png = await Shell.Thumbnail(source, 96, iconOnly: true);
        if (png != null) lock (Gate) Icons[id] = png;
        return png;
    }
}
