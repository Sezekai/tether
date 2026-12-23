namespace Tether.Agent;

/// <summary>Programs in the Start menu, so the phone can add an app by picking it from a list.</summary>
public static class StartMenu
{
    static List<StartMenuItem>? _cache;
    static long _cachedAt;
    static readonly SemaphoreSlim Gate = new(1, 1);

    static IEnumerable<string> Folders() => new[]
    {
        Environment.GetFolderPath(Environment.SpecialFolder.Programs),
        Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms),
    }.Where(Directory.Exists);

    public static async Task<List<StartMenuItem>> List()
    {
        await Gate.WaitAsync();
        try
        {
            if (_cache != null && Environment.TickCount64 - _cachedAt < 300000) return _cache;
            var items = new List<StartMenuItem>();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var folder in Folders())
            {
                foreach (var lnk in Directory.EnumerateFiles(folder, "*.lnk", new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true }))
                {
                    var name = Path.GetFileNameWithoutExtension(lnk);
                    if (name.Contains("uninstall", StringComparison.OrdinalIgnoreCase) || name.Contains("readme", StringComparison.OrdinalIgnoreCase)) continue;
                    var (target, _) = await Shell.ReadShortcut(lnk);
                    if (target.Length > 0 && !target.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) continue; // links to web pages, documents
                    if (!seen.Add(name + "|" + target)) continue;
                    items.Add(new StartMenuItem(name, lnk, target));
                }
            }
            // Microsoft Store apps (Claude, for one) have no shortcut file.
            var names = new HashSet<string>(items.Select(i => i.Name), StringComparer.OrdinalIgnoreCase);
            foreach (var pk in await Task.Run(Versioned.PackagedApps))
                if (names.Add(pk.Name)) items.Add(pk);
            _cache = items.OrderBy(i => i.Name, StringComparer.OrdinalIgnoreCase).ToList();
            _cachedAt = Environment.TickCount64;
            return _cache;
        }
        finally { Gate.Release(); }
    }

    public static async Task<bool> IsListed(string path)
    {
        var items = await List();
        return items.Any(i => i.Path.Equals(path, StringComparison.OrdinalIgnoreCase));
    }

    /// <summary>The Start menu entry for a path (a shortcut or a Microsoft Store app ID), if there is one.</summary>
    public static async Task<StartMenuItem?> Find(string path) =>
        (await List()).FirstOrDefault(i => i.Path.Equals(path, StringComparison.OrdinalIgnoreCase));

    /// <summary>The Microsoft Store app whose program is this one (any version), if any.</summary>
    public static async Task<StartMenuItem?> PackagedFor(string exe) =>
        (await List()).FirstOrDefault(i => i.Path.StartsWith("shell:", StringComparison.OrdinalIgnoreCase) && Versioned.Same(i.Target, exe));

    /// <summary>Forget the list, so the next look reads the Start menu again (after an app was installed).</summary>
    public static void Forget() => _cache = null;
}
