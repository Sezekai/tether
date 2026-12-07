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
}
