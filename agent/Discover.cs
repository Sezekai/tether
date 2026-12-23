using System.Text.Json;

namespace Tether.Agent;

/// <summary>
/// Finds your apps on the PC that aren't in Tether's list yet (a new app like Orbit), and new places for
/// apps in the list whose program has gone (moved to another folder). Nothing is added or changed by
/// itself: the phone and the PC window show what was found, and you choose.
///
/// Where it looks: the folder Tether sits in (E:\Pictures, beside your other apps), the folders your
/// listed apps sit in, and any folders added under "Where to look". In each it checks every folder
/// &lt;Name&gt;\App\ (and one level deeper) for app-info.json, which every app built to the updates kit has,
/// or for &lt;Name&gt;.exe. It also looks for Claude.
/// </summary>
public static class Discover
{
    static readonly object Gate = new();
    static List<FoundAppDto> _items = new();
    static bool _scanning;
    static long _scannedAt;
    static readonly AutoResetEvent Wake = new(false);
    static readonly HashSet<string> Skip = new(StringComparer.OrdinalIgnoreCase)
    {
        "Windows", "Program Files", "Program Files (x86)", "ProgramData", "$Recycle.Bin", "System Volume Information",
        "node_modules", ".git", ".update", ".update-tether", "App.old", "AppData",
    };

    public static void Start()
    {
        new Thread(() =>
        {
            Thread.Sleep(15000);
            while (true)
            {
                Scan();
                Wake.WaitOne(TimeSpan.FromMinutes(30));
            }
        }) { IsBackground = true, Name = "discover" }.Start();
    }

    /// <summary>Look again now (in the background).</summary>
    public static void Poke() { lock (Gate) _scanning = true; Wake.Set(); }

    public static FoundDto Get()
    {
        lock (Gate)
        {
            // Drop what was added, fixed or dismissed since the last look.
            var shown = _items.Where(Still).ToList();
            return new FoundDto(shown, _scanning, _scannedAt, Config.Settings.AppFolders.ToList());
        }
    }

    public static bool IsFound(string path)
    {
        lock (Gate) return _items.Any(i => i.Path.Equals(path, StringComparison.OrdinalIgnoreCase));
    }

    public static FoundAppDto? Item(string key)
    {
        lock (Gate) return _items.FirstOrDefault(i => i.Key == key);
    }

    static bool Still(FoundAppDto f)
    {
        if (Config.Settings.DismissedFound.Contains(f.Key)) return false;
        if (f.Kind == "moved")
        {
            var app = Config.Apps.FirstOrDefault(a => a.Id == f.AppId);
            return app != null && !Apps.PathOk(app);
        }
        return !Listed(f.Exe, f.Path);
    }

    static bool Listed(string exe, string path) =>
        Config.Apps.Any(a => a.Path.Equals(path, StringComparison.OrdinalIgnoreCase) || Versioned.Same(a.Exe, exe) || Versioned.Same(a.Path, exe));

    public static void Dismiss(string key)
    {
        if (!Config.Settings.DismissedFound.Contains(key)) Config.Settings.DismissedFound.Add(key);
        Config.SaveSettings();
    }

    public static void SetFolders(List<string> folders)
    {
        Config.Settings.AppFolders = folders.Select(f => f.Trim().TrimEnd('\\')).Where(f => f.Length > 0).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
        Config.SaveSettings();
        Poke();
    }

    /// <summary>Adds a found app to the list, or points a listed app at its new place.</summary>
    public static async Task<(bool Ok, string Message)> Use(string key)
    {
        var f = Item(key);
        if (f == null || !Still(f)) return (false, "That app isn't in the found list any more. Look again.");
        var existing = f.Kind == "moved" ? Config.Apps.FirstOrDefault(a => a.Id == f.AppId) : null;
        var d = existing != null
            ? new AppEditDto(existing.Id, existing.Name, f.Path, existing.Args, "", existing.Readiness, existing.Port, existing.KeepAwake, existing.AutoCloseMinutes)
            : new AppEditDto(null, f.Name, f.Path, "", "", "window", 0, f.Name.Equals("Claude", StringComparison.OrdinalIgnoreCase) ? "running" : "connected", 0);
        var (ok, msg, _) = await Apps.Save(d, local: true);
        if (ok && existing != null) msg = $"{existing.Name} now opens from {f.Folder}.";
        return (ok, msg);
    }

    static void Scan()
    {
        lock (Gate) _scanning = true;
        var found = new List<FoundAppDto>();
        try
        {
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var root in Roots())
            {
                foreach (var dir in Dirs(root))
                {
                    foreach (var c in Candidates(dir))
                        if (seen.Add(Versioned.Key(c.Exe))) found.Add(c);
                    foreach (var sub in Dirs(dir).Take(300))
                        foreach (var c in Candidates(sub, needInfo: true))
                            if (seen.Add(Versioned.Key(c.Exe))) found.Add(c);
                }
            }
            foreach (var c in ClaudeCandidates())
                if (seen.Add(Versioned.Key(c.Exe))) found.Add(c);

            found = found.Select(Classify).Where(f => f != null).Select(f => f!).ToList();
            var fresh = found.Where(f => f.Kind == "new" && !Config.Settings.DismissedFound.Contains(f.Key)).ToList();
            if (fresh.Count > 0) Log.Info($"Found {string.Join(", ", fresh.Select(f => f.Name))} on this PC (not in your apps yet).");
        }
        catch (Exception ex) { Log.Warn($"Looking for your apps didn't finish: {ex.Message}"); }
        lock (Gate)
        {
            _items = found;
            _scanning = false;
            _scannedAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        }
    }

    static IEnumerable<string> Roots()
    {
        var roots = new List<string>(Config.Settings.AppFolders);
        if (Directory.GetParent(Paths.Root)?.FullName is { } beside) roots.Add(beside);
        foreach (var a in Config.Apps)
        {
            // E:\Pictures\Docket\App\Docket.exe → E:\Pictures
            var file = File.Exists(a.Exe) ? a.Exe : a.Path;
            if (file.StartsWith("shell:", StringComparison.OrdinalIgnoreCase) || file.Contains("\\WindowsApps\\", StringComparison.OrdinalIgnoreCase)) continue;
            var dir = Path.GetDirectoryName(file);
            if (dir == null) continue;
            if (Path.GetFileName(dir).Equals("App", StringComparison.OrdinalIgnoreCase)) dir = Path.GetDirectoryName(dir);
            var root = dir == null ? null : Path.GetDirectoryName(dir);
            if (root != null) roots.Add(root);
        }
        return roots.Where(r => !string.IsNullOrEmpty(r) && Directory.Exists(r))
            .Select(r => Path.GetFullPath(r).TrimEnd('\\'))
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Where(r => !r.StartsWith(Environment.GetFolderPath(Environment.SpecialFolder.Windows), StringComparison.OrdinalIgnoreCase));
    }

    static IEnumerable<string> Dirs(string dir)
    {
        try
        {
            return Directory.EnumerateDirectories(dir, "*", new EnumerationOptions { IgnoreInaccessible = true, AttributesToSkip = FileAttributes.Hidden | FileAttributes.System | FileAttributes.ReparsePoint })
                .Where(d => !Skip.Contains(Path.GetFileName(d)) && !Path.GetFileName(d).StartsWith('.'))
                .ToList();
        }
        catch { return Array.Empty<string>(); }
    }

    /// <summary>An app in this folder: &lt;dir&gt;\App\app-info.json, &lt;dir&gt;\app-info.json, or &lt;dir&gt;\App\&lt;dir&gt;.exe.</summary>
    static IEnumerable<FoundAppDto> Candidates(string dir, bool needInfo = false)
    {
        var name = Path.GetFileName(dir);
        if (Path.GetFullPath(dir).TrimEnd('\\').Equals(Paths.Root.TrimEnd('\\'), StringComparison.OrdinalIgnoreCase)) yield break; // Tether
        foreach (var folder in new[] { Path.Combine(dir, "App"), dir })
        {
            var info = Path.Combine(folder, "app-info.json");
            if (!File.Exists(info)) continue;
            FoundAppDto? f = null;
            try
            {
                using var doc = JsonDocument.Parse(File.ReadAllText(info).TrimStart('\uFEFF'));
                var r = doc.RootElement;
                string S(string k) => r.TryGetProperty(k, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() ?? "" : "";
                var exe = Path.Combine(folder, S("exe"));
                bool tether = S("id").Equals("tether", StringComparison.OrdinalIgnoreCase);
                if (!tether && S("exe").Length > 0 && File.Exists(exe))
                    f = new FoundAppDto("", S("name").Length > 0 ? S("name") : name, exe, exe, folder, S("version"), S("repo"), "new", "", "");
            }
            catch { }
            if (f != null) yield return f;
            yield break; // a folder with app-info.json is never guessed from its name
        }
        if (needInfo) yield break;
        var plain = Path.Combine(dir, "App", name + ".exe");
        if (File.Exists(plain)) yield return new FoundAppDto("", name, plain, plain, Path.GetDirectoryName(plain)!, "", "", "new", "", "");
    }

    /// <summary>Claude: the Microsoft Store app, or the older installer's launcher.</summary>
    static IEnumerable<FoundAppDto> ClaudeCandidates()
    {
        StartMenuItem? store = null;
        try { store = StartMenu.List().GetAwaiter().GetResult().FirstOrDefault(i => i.Name.Equals("Claude", StringComparison.OrdinalIgnoreCase) && i.Path.StartsWith("shell:", StringComparison.OrdinalIgnoreCase)); } catch { }
        if (store != null)
        {
            yield return new FoundAppDto("", "Claude", store.Path, store.Target, "Microsoft Store app", "", "", "new", "", "");
            yield break;
        }
        var old = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AnthropicClaude", "claude.exe");
        if (File.Exists(old)) yield return new FoundAppDto("", "Claude", old, old, Path.GetDirectoryName(old)!, "", "", "new", "", "");
    }

    /// <summary>New (not in the list), a new place for a listed app whose program has gone, or already listed (null).</summary>
    static FoundAppDto? Classify(FoundAppDto f)
    {
        if (Listed(f.Exe, f.Path)) return null;
        var exeName = Path.GetFileName(f.Exe);
        var gone = Config.Apps.FirstOrDefault(a => !Apps.PathOk(a) &&
            (a.Name.Equals(f.Name, StringComparison.OrdinalIgnoreCase)
             || Path.GetFileName(a.Exe).Equals(exeName, StringComparison.OrdinalIgnoreCase)
             || Path.GetFileName(a.Path).Equals(exeName, StringComparison.OrdinalIgnoreCase)));
        var key = (f.Repo.Length > 0 ? f.Repo : Versioned.Key(f.Exe)).ToLowerInvariant();
        return gone != null
            ? f with { Kind = "moved", AppId = gone.Id, AppName = gone.Name, Key = "moved:" + gone.Id + ":" + Versioned.Key(f.Exe) }
            : f with { Key = key };
    }
}
