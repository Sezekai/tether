namespace Tether.Agent;

/// <summary>
/// Where Tether keeps things (STANDARDS.md section 3).
///   Root:  the folder above App\ when the program sits in a folder called App, else the program's folder.
///   Data:  %LOCALAPPDATA%\Tether (settings, paired phones, app list, logs, move log).
/// TETHER_ROOT and TETHER_DATA replace them for tests and CI. A pointer file in
/// %LOCALAPPDATA%\Tether\data-location.txt remembers a moved data folder.
/// </summary>
public static class Paths
{
    public static string Root { get; private set; } = "";
    public static string Data { get; private set; } = "";
    public static string DefaultData => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Tether");
    public static string PointerFile => Path.Combine(DefaultData, "data-location.txt");
    public static string Logs => Path.Combine(Data, "logs");
    public static string AppDir => AppContext.BaseDirectory.TrimEnd('\\', '/');

    /// <summary>The Flutter window that ships beside the helper (App\Window\TetherWindow.exe).</summary>
    public static string WindowExe => Path.Combine(AppDir, "Window", "TetherWindow.exe");

    public static void Init()
    {
        var envRoot = Environment.GetEnvironmentVariable("TETHER_ROOT");
        if (!string.IsNullOrWhiteSpace(envRoot)) Root = envRoot;
        else
        {
            var dir = new DirectoryInfo(AppDir);
            Root = dir.Name.Equals("App", StringComparison.OrdinalIgnoreCase) && dir.Parent != null ? dir.Parent.FullName : dir.FullName;
        }

        var envData = Environment.GetEnvironmentVariable("TETHER_DATA");
        if (!string.IsNullOrWhiteSpace(envData)) Data = envData;
        else
        {
            Data = DefaultData;
            try
            {
                if (File.Exists(PointerFile))
                {
                    var moved = File.ReadAllText(PointerFile).Trim();
                    if (moved.Length > 0 && Directory.Exists(moved)) Data = moved;
                }
            }
            catch { /* fall back to the default */ }
        }
        Directory.CreateDirectory(Data);
        Directory.CreateDirectory(Logs);
    }

    public static string DataFile(string name) => Path.Combine(Data, name);

    /// <summary>Writes a temporary file, then renames it over the old one, so a crash never leaves half a file.</summary>
    public static void WriteAllTextSafe(string path, string text)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var tmp = path + ".tmp";
        File.WriteAllText(tmp, text);
        File.Move(tmp, path, overwrite: true);
    }

    public static long FolderSize(string path)
    {
        long total = 0;
        try
        {
            foreach (var f in new DirectoryInfo(path).EnumerateFiles("*", new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true }))
                total += f.Length;
        }
        catch { }
        return total;
    }
}
