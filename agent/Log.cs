using System.Text;

namespace Tether.Agent;

public sealed record LogLine(long Id, string Time, string Level, string Text);

/// <summary>
/// The helper's log: kept in memory for the app's log drawer and written to
/// logs\tether-&lt;date&gt;.log. The last 8 runs' files are kept.
/// </summary>
public static class Log
{
    static readonly object Gate = new();
    static readonly List<LogLine> Lines = new();
    static long _next = 1;
    static StreamWriter? _file;

    public static void Init()
    {
        try
        {
            var dir = Paths.Logs;
            var old = new DirectoryInfo(dir).GetFiles("tether-*.log").OrderByDescending(f => f.CreationTimeUtc).Skip(7);
            foreach (var f in old) { try { f.Delete(); } catch { } }
            var name = Path.Combine(dir, $"tether-{DateTime.Now:yyyy-MM-dd_HH-mm-ss}.log");
            _file = new StreamWriter(new FileStream(name, FileMode.Create, FileAccess.Write, FileShare.ReadWrite), new UTF8Encoding(false)) { AutoFlush = true };
        }
        catch { _file = null; }
    }

    public static string? CurrentFile => (_file?.BaseStream as FileStream)?.Name;

    public static void Info(string text) => Write("info", text);
    public static void Warn(string text) => Write("warn", text);
    public static void Error(string text) => Write("error", text);

    static void Write(string level, string text)
    {
        lock (Gate)
        {
            var line = new LogLine(_next++, DateTime.Now.ToString("HH:mm:ss"), level, text);
            Lines.Add(line);
            if (Lines.Count > 2000) Lines.RemoveRange(0, Lines.Count - 2000);
            try { _file?.WriteLine($"{DateTime.Now:yyyy-MM-dd HH:mm:ss} [{level}] {text}"); } catch { }
        }
    }

    public static List<LogLine> Since(long id)
    {
        lock (Gate) return Lines.Where(l => l.Id > id).TakeLast(500).ToList();
    }

    public static void Crash(Exception ex, string what)
    {
        Error($"{what}: {ex}");
        try
        {
            File.AppendAllText(Path.Combine(Paths.Logs, $"crash-{DateTime.Now:yyyy-MM-dd}.txt"),
                $"{DateTime.Now:yyyy-MM-dd HH:mm:ss} while {what}\r\n{ex}\r\n\r\n");
        }
        catch { }
    }
}
