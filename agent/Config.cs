using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Tether.Agent;

/// <summary>Settings, the app list and paired phones, kept as JSON in the data folder.</summary>
public static class Config
{
    static readonly object Gate = new();
    public static Settings Settings { get; private set; } = new();
    public static List<AppEntry> Apps { get; private set; } = new();
    public static List<Device> Devices { get; private set; } = new();
    public static string LocalToken { get; private set; } = "";

    static string SettingsFile => Paths.DataFile("settings.json");
    static string AppsFile => Paths.DataFile("apps.json");
    static string DevicesFile => Paths.DataFile("phones.json");
    public static string LocalFile => Paths.DataFile("local.json");

    public static void Load()
    {
        Settings = Read(SettingsFile, J.Default.Settings) ?? new Settings();
        Apps = Read(AppsFile, J.Default.ListAppEntry) ?? new List<AppEntry>();
        Devices = Read(DevicesFile, J.Default.ListDevice) ?? new List<Device>();
        if (Settings.HiddenFolders.Count == 0) Settings.HiddenFolders = DefaultHidden();
        Settings.SleepAgainMinutes = Math.Clamp(Settings.SleepAgainMinutes, 1, 240);
        if (Settings.Port is < 1024 or > 65535) Settings.Port = 47821;
        var envPort = Environment.GetEnvironmentVariable("TETHER_PORT");
        if (int.TryParse(envPort, out var p) && p > 0) Settings.Port = p;
    }

    static T? Read<T>(string path, System.Text.Json.Serialization.Metadata.JsonTypeInfo<T> info)
    {
        try
        {
            if (!File.Exists(path)) return default;
            return JsonSerializer.Deserialize(File.ReadAllText(path), info);
        }
        catch (Exception ex)
        {
            Log.Warn($"{Path.GetFileName(path)} couldn't be read ({ex.Message}). Starting it fresh; the old file was kept as .broken.");
            try { File.Copy(path, path + ".broken", true); } catch { }
            return default;
        }
    }

    public static void SaveSettings() { lock (Gate) Paths.WriteAllTextSafe(SettingsFile, JsonSerializer.Serialize(Settings, J.Default.Settings)); }
    public static void SaveApps() { lock (Gate) Paths.WriteAllTextSafe(AppsFile, JsonSerializer.Serialize(Apps, J.Default.ListAppEntry)); }
    public static void SaveDevices() { lock (Gate) Paths.WriteAllTextSafe(DevicesFile, JsonSerializer.Serialize(Devices, J.Default.ListDevice)); }

    public static List<string> DefaultHidden()
    {
        var win = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
        var sys = Path.GetPathRoot(win) ?? @"C:\";
        var list = new List<string>
        {
            win,
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
            Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
            Path.Combine(sys, "Recovery"),
            Path.Combine(sys, "PerfLogs"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "AppData"),
        };
        return list.Where(s => !string.IsNullOrWhiteSpace(s)).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
    }

    // ---------- Local token (for the Tether window on this PC) ----------

    public static void WriteLocalFile(int port)
    {
        LocalToken = NewToken();
        var json = $"{{\"port\":{port},\"token\":\"{LocalToken}\",\"pid\":{Environment.ProcessId}}}";
        Paths.WriteAllTextSafe(LocalFile, json);
    }

    public static string NewToken() => Convert.ToBase64String(RandomNumberGenerator.GetBytes(32)).Replace('+', '-').Replace('/', '_').TrimEnd('=');
    public static string Hash(string token) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(token)));

    // ---------- Pairing ----------

    static string? _code;
    static long _codeExpires;
    static int _codeTries;

    public static PairCodeDto NewPairCode()
    {
        lock (Gate)
        {
            _code = RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6");
            _codeExpires = DateTimeOffset.UtcNow.AddMinutes(5).ToUnixTimeMilliseconds();
            _codeTries = 0;
            Log.Info("A pairing code was made. It works for 5 minutes.");
            return new PairCodeDto(_code, _codeExpires);
        }
    }

    public static bool CanPair => _code != null && DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() < _codeExpires;

    public static (Device? Device, string Token, string Error) Pair(string code, string name, string ip)
    {
        lock (Gate)
        {
            if (!CanPair) return (null, "", "There's no pairing code right now. On the PC, open Tether and choose Pair a phone.");
            if (code.Trim() != _code)
            {
                _codeTries++;
                if (_codeTries >= 5) { _code = null; Log.Warn("Pairing code cancelled after 5 wrong tries."); return (null, "", "That code was wrong too many times. Make a new one on the PC."); }
                return (null, "", "That code doesn't match the one on the PC.");
            }
            _code = null;
            var token = NewToken();
            var dev = new Device
            {
                Name = string.IsNullOrWhiteSpace(name) ? "Phone" : name.Trim(),
                TokenHash = Hash(token),
                PairedAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                LastSeen = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                LastIp = ip,
            };
            Devices.Add(dev);
            SaveDevices();
            Log.Info($"Paired with \"{dev.Name}\" ({ip}).");
            return (dev, token, "");
        }
    }

    public static Device? FindDevice(string token)
    {
        if (string.IsNullOrEmpty(token)) return null;
        var h = Hash(token);
        lock (Gate) return Devices.FirstOrDefault(d => d.TokenHash == h);
    }

    // ---------- First run: find the owner's apps ----------

    /// <summary>Adds the owner's other apps that sit beside Tether (E:\Pictures\&lt;App&gt;\App\&lt;App&gt;.exe) and Claude.</summary>
    public static void FindAppsOnFirstRun()
    {
        if (Settings.FirstRunDone) return;
        try
        {
            var parent = Directory.GetParent(Paths.Root)?.FullName;
            if (parent != null && Directory.Exists(parent))
            {
                foreach (var dir in Directory.GetDirectories(parent))
                {
                    var name = Path.GetFileName(dir);
                    if (name.Equals("Tether", StringComparison.OrdinalIgnoreCase)) continue;
                    foreach (var exe in new[] { Path.Combine(dir, "App", name + ".exe"), Path.Combine(dir, name + ".exe") })
                    {
                        if (File.Exists(exe)) { AddFound(name, exe, "connected"); break; }
                    }
                }
            }
            var claude = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AnthropicClaude", "claude.exe");
            if (File.Exists(claude)) AddFound("Claude", claude, "running");
            else
            {
                var lnk = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Anthropic", "Claude.lnk");
                var lnk2 = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Claude.lnk");
                var found = File.Exists(lnk) ? lnk : File.Exists(lnk2) ? lnk2 : null;
                if (found != null) AddFound("Claude", found, "running");
            }
        }
        catch (Exception ex) { Log.Warn($"Looking for your apps didn't finish: {ex.Message}"); }
        Settings.FirstRunDone = true;
        SaveSettings();
        SaveApps();
    }

    static void AddFound(string name, string path, string keepAwake)
    {
        if (Apps.Any(a => a.Path.Equals(path, StringComparison.OrdinalIgnoreCase))) return;
        Apps.Add(new AppEntry
        {
            Name = name,
            Path = path,
            Exe = path.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) ? path : "",
            KeepAwake = keepAwake,
            Order = Apps.Count,
        });
        Log.Info($"Found {name} at {path} and added it to your apps.");
    }
}

/// <summary>Starts Tether when you log in, with a shortcut in your Startup folder (no admin, no registry).</summary>
public static class Startup
{
    static string LinkPath => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Startup), "Tether.lnk");

    public static bool IsOn => File.Exists(LinkPath);

    public static void Set(bool on)
    {
        try
        {
            if (on)
            {
                var exe = Environment.ProcessPath ?? "";
                var ok = Shell.CreateShortcut(LinkPath, exe, "--startup", Path.GetDirectoryName(exe) ?? "").GetAwaiter().GetResult();
                Log.Info(ok ? "Tether will start when you log in." : "The Startup shortcut couldn't be made.");
            }
            else if (File.Exists(LinkPath))
            {
                // Our own shortcut, not the owner's file: a normal delete is fine.
                File.Delete(LinkPath);
                Log.Info("Tether won't start by itself when you log in.");
            }
            Config.Settings.StartWithWindows = on;
            Config.SaveSettings();
        }
        catch (Exception ex) { Log.Warn($"Changing \"Start with Windows\" failed: {ex.Message}"); }
    }

    /// <summary>Keeps the shortcut in step with the setting (and with where Tether now lives).</summary>
    public static void Sync()
    {
        if (Environment.GetEnvironmentVariable("TETHER_DATA") != null) return; // tests and CI
        if (Config.Settings.StartWithWindows) Set(true);
    }
}

/// <summary>Opens the Tether window on this PC, or brings it forward if it's already open.</summary>
public static class WindowLauncher
{
    static Process? _proc;

    public static void Open(string? screen = null)
    {
        try
        {
            if (_proc is { HasExited: false })
            {
                Windows.BringToFront(_proc.Id);
                if (screen != null) PendingScreen = screen;
                return;
            }
            var exe = Paths.WindowExe;
            if (!File.Exists(exe)) { Log.Warn($"The Tether window wasn't found at {exe}."); return; }
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(exe)! };
            if (screen != null) psi.ArgumentList.Add("--screen=" + screen);
            _proc = Process.Start(psi);
        }
        catch (Exception ex) { Log.Warn($"The Tether window couldn't open: {ex.Message}"); }
    }

    /// <summary>A screen the window should switch to when it next asks (set when it was already open).</summary>
    public static string? PendingScreen { get; set; }
}
