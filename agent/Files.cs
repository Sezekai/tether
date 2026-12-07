using System.Diagnostics;
using System.Text.Json;
using Microsoft.AspNetCore.Http;

namespace Tether.Agent;

/// <summary>
/// The PC's files, as the phone sees them: browse, search, preview, copy both ways,
/// open on the PC, rename, move and send to the Recycle Bin. Nothing is ever overwritten
/// or permanently deleted, and every move and rename can be undone.
/// </summary>
public static class Files
{
    // ---------- What the phone may see ----------

    static readonly string[] AlwaysHiddenNames = { "$Recycle.Bin", "System Volume Information", "$WinREAgent", "Config.Msi" };

    public static string? Allowed(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return null;
        string full;
        try { full = Path.GetFullPath(raw.Trim()); } catch { return null; }
        if (full.StartsWith(@"\\?\") || full.StartsWith(@"\\.\")) return null;
        foreach (var seg in full.Split('\\'))
            if (AlwaysHiddenNames.Any(n => n.Equals(seg, StringComparison.OrdinalIgnoreCase))) return null;
        foreach (var hidden in Config.Settings.HiddenFolders)
            if (IsUnder(full, hidden)) return null;
        if (Config.Settings.VisibleFolders.Count > 0)
            return Config.Settings.VisibleFolders.Any(v => IsUnder(full, v)) ? full : null;
        var root = Path.GetPathRoot(full);
        return string.IsNullOrEmpty(root) ? null : full;
    }

    static bool IsUnder(string path, string folder)
    {
        if (string.IsNullOrWhiteSpace(folder)) return false;
        var f = folder.TrimEnd('\\');
        return path.Equals(f, StringComparison.OrdinalIgnoreCase) || path.StartsWith(f + "\\", StringComparison.OrdinalIgnoreCase);
    }

    public static RootsDto Roots()
    {
        var drives = Monitor.Drives().Where(d => Allowed(d.Path) != null || Config.Settings.VisibleFolders.Count > 0).ToList();
        if (Config.Settings.VisibleFolders.Count > 0)
            drives = drives.Where(d => Config.Settings.VisibleFolders.Any(v => v.StartsWith(d.Name, StringComparison.OrdinalIgnoreCase))).ToList();
        var folders = new List<FileEntry>();
        var candidates = Config.Settings.VisibleFolders.Count > 0
            ? Config.Settings.VisibleFolders
            : new List<string>
            {
                Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads"),
                Environment.GetFolderPath(Environment.SpecialFolder.MyPictures),
                Environment.GetFolderPath(Environment.SpecialFolder.MyVideos),
                Environment.GetFolderPath(Environment.SpecialFolder.MyMusic),
                @"E:\Pictures",
            };
        foreach (var c in candidates.Distinct(StringComparer.OrdinalIgnoreCase))
        {
            try
            {
                if (Allowed(c) is string ok && Directory.Exists(ok))
                    folders.Add(new FileEntry(Path.GetFileName(ok.TrimEnd('\\')) is { Length: > 0 } n ? n : ok, ok, true, 0, ToMs(Directory.GetLastWriteTimeUtc(ok)), ""));
            }
            catch { }
        }
        return new RootsDto(drives, folders);
    }

    static long ToMs(DateTime utc) => new DateTimeOffset(utc).ToUnixTimeMilliseconds();

    public static (FolderDto? Folder, string Error) List(string? raw)
    {
        var dir = Allowed(raw);
        if (dir == null) return (null, "That folder isn't visible to the phone. Visible folders are chosen in Tether's settings on the PC.");
        if (!Directory.Exists(dir))
        {
            var root = Path.GetPathRoot(dir) ?? "";
            if (root.Length > 0 && !Directory.Exists(root)) return (null, $"Drive {root.TrimEnd('\\')} isn't connected.");
            return (null, "That folder doesn't exist any more.");
        }
        var entries = new List<FileEntry>();
        int hidden = 0;
        try
        {
            var di = new DirectoryInfo(dir);
            foreach (var e in di.EnumerateFileSystemInfos("*", new EnumerationOptions { IgnoreInaccessible = true, AttributesToSkip = 0 }))
            {
                bool sysHidden = (e.Attributes & FileAttributes.Hidden) != 0 || (e.Attributes & FileAttributes.System) != 0;
                if (sysHidden || Allowed(e.FullName) == null) { hidden++; continue; }
                entries.Add(ToEntry(e));
            }
        }
        catch (UnauthorizedAccessException) { return (null, "Windows doesn't let Tether open that folder."); }
        catch (IOException ex) { return (null, $"That folder couldn't be read: {ex.Message}"); }
        entries = entries.OrderByDescending(e => e.Dir).ThenBy(e => e.Name, StringComparer.OrdinalIgnoreCase).ToList();
        var parent = Directory.GetParent(dir)?.FullName ?? "";
        if (Allowed(parent) == null) parent = "";
        return (new FolderDto(dir, parent, entries, hidden), "");
    }

    static FileEntry ToEntry(FileSystemInfo e)
    {
        bool isDir = (e.Attributes & FileAttributes.Directory) != 0;
        long size = isDir ? 0 : ((FileInfo)e).Length;
        return new FileEntry(e.Name, e.FullName, isDir, size, ToMs(e.LastWriteTimeUtc), isDir ? "" : e.Extension.TrimStart('.').ToLowerInvariant());
    }

    // ---------- Reading and writing files ----------

    static readonly Dictionary<string, string> Mime = new(StringComparer.OrdinalIgnoreCase)
    {
        ["jpg"] = "image/jpeg", ["jpeg"] = "image/jpeg", ["png"] = "image/png", ["gif"] = "image/gif", ["webp"] = "image/webp",
        ["bmp"] = "image/bmp", ["avif"] = "image/avif", ["heic"] = "image/heic", ["svg"] = "image/svg+xml",
        ["mp4"] = "video/mp4", ["m4v"] = "video/mp4", ["webm"] = "video/webm", ["mkv"] = "video/x-matroska", ["mov"] = "video/quicktime", ["avi"] = "video/x-msvideo",
        ["mp3"] = "audio/mpeg", ["m4a"] = "audio/mp4", ["flac"] = "audio/flac", ["wav"] = "audio/wav", ["ogg"] = "audio/ogg", ["opus"] = "audio/opus",
        ["pdf"] = "application/pdf", ["txt"] = "text/plain; charset=utf-8", ["md"] = "text/plain; charset=utf-8", ["log"] = "text/plain; charset=utf-8",
        ["json"] = "application/json", ["csv"] = "text/csv", ["html"] = "text/html", ["xml"] = "text/xml",
        ["docx"] = "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        ["xlsx"] = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        ["pptx"] = "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        ["doc"] = "application/msword", ["xls"] = "application/vnd.ms-excel", ["zip"] = "application/zip", ["cbz"] = "application/vnd.comicbook+zip",
        ["epub"] = "application/epub+zip", ["apk"] = "application/vnd.android.package-archive",
    };

    public static string MimeFor(string path) => Mime.GetValueOrDefault(Path.GetExtension(path).TrimStart('.'), "application/octet-stream");

    /// <summary>Sends a file, with byte ranges so videos can be scrubbed and copies can resume.</summary>
    public static async Task Send(HttpContext ctx, string? raw, bool download)
    {
        var path = Allowed(raw);
        if (path == null || !File.Exists(path)) { ctx.Response.StatusCode = 404; await Server.Json(ctx, new ErrorDto("That file isn't there or isn't visible to the phone."), J.Default.ErrorDto); return; }
        var fi = new FileInfo(path);
        long length = fi.Length, start = 0, end = length - 1;
        var range = ctx.Request.Headers.Range.ToString();
        bool partial = false;
        if (range.StartsWith("bytes=") && length > 0)
        {
            var parts = range[6..].Split(',')[0].Split('-');
            if (long.TryParse(parts[0], out var s)) { start = s; if (parts.Length > 1 && long.TryParse(parts[1], out var e)) end = Math.Min(e, length - 1); }
            else if (parts.Length > 1 && long.TryParse(parts[1], out var suffix)) { start = Math.Max(0, length - suffix); }
            if (start > end || start >= length) { ctx.Response.StatusCode = 416; ctx.Response.Headers.ContentRange = $"bytes */{length}"; return; }
            partial = true;
        }
        ctx.Response.StatusCode = partial ? 206 : 200;
        ctx.Response.ContentType = MimeFor(path);
        ctx.Response.Headers.AcceptRanges = "bytes";
        ctx.Response.Headers.LastModified = fi.LastWriteTimeUtc.ToString("R");
        if (partial) ctx.Response.Headers.ContentRange = $"bytes {start}-{end}/{length}";
        ctx.Response.ContentLength = length == 0 ? 0 : end - start + 1;
        if (download) ctx.Response.Headers.ContentDisposition = $"attachment; filename*=UTF-8''{Uri.EscapeDataString(fi.Name)}";
        if (ctx.Request.Method == "HEAD" || length == 0) return;
        Interlocked.Increment(ref Awake.ActiveTransfers);
        try
        {
            await using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 1 << 16, true);
            fs.Seek(start, SeekOrigin.Begin);
            long left = end - start + 1;
            var buf = new byte[1 << 16];
            while (left > 0)
            {
                int n = await fs.ReadAsync(buf.AsMemory(0, (int)Math.Min(buf.Length, left)), ctx.RequestAborted);
                if (n <= 0) break;
                await ctx.Response.Body.WriteAsync(buf.AsMemory(0, n), ctx.RequestAborted);
                left -= n;
            }
        }
        catch (OperationCanceledException) { }
        catch (IOException) { }
        finally { Interlocked.Decrement(ref Awake.ActiveTransfers); }
    }

    /// <summary>Receives a file from the phone. It's written as a .part file first, then given a name that's free.</summary>
    public static async Task<(bool Ok, string Message, FileEntry? Entry)> Receive(HttpContext ctx, string? dirRaw, string? name)
    {
        var dir = Allowed(dirRaw);
        if (dir == null || !Directory.Exists(dir)) return (false, "That folder isn't there or isn't visible to the phone.", null);
        name = SafeName(name);
        if (name.Length == 0) return (false, "The file needs a name.", null);
        var part = Path.Combine(dir, $".{name}.{Guid.NewGuid():N}.tether-part");
        Interlocked.Increment(ref Awake.ActiveTransfers);
        try
        {
            await using (var fs = new FileStream(part, FileMode.CreateNew, FileAccess.Write, FileShare.None, 1 << 16, true))
            {
                File.SetAttributes(part, FileAttributes.Hidden);
                await ctx.Request.Body.CopyToAsync(fs, 1 << 16, ctx.RequestAborted);
            }
            var dest = FreeName(Path.Combine(dir, name));
            File.Move(part, dest);
            File.SetAttributes(dest, FileAttributes.Normal);
            Log.Info($"Received {Path.GetFileName(dest)} from the phone into {dir}.");
            return (true, $"Saved as {Path.GetFileName(dest)}.", ToEntry(new FileInfo(dest)));
        }
        catch (Exception ex)
        {
            // Our own half-written temporary file: a normal delete is fine.
            try { if (File.Exists(part)) File.Delete(part); } catch { }
            return (false, ex is OperationCanceledException ? "The copy was stopped." : $"The file couldn't be saved: {ex.Message}", null);
        }
        finally { Interlocked.Decrement(ref Awake.ActiveTransfers); }
    }

    public static string SafeName(string? name)
    {
        name = (name ?? "").Trim();
        foreach (var c in Path.GetInvalidFileNameChars()) name = name.Replace(c, '_');
        return name.Trim('.', ' ');
    }

    /// <summary>"name.ext", or "name (2).ext", "name (3).ext"… whichever is free. Nothing is ever overwritten.</summary>
    public static string FreeName(string path)
    {
        if (!File.Exists(path) && !Directory.Exists(path)) return path;
        var dir = Path.GetDirectoryName(path)!;
        var stem = Path.GetFileNameWithoutExtension(path);
        var ext = Path.GetExtension(path);
        if (Directory.Exists(path)) { stem = Path.GetFileName(path); ext = ""; }
        for (int i = 2; ; i++)
        {
            var c = Path.Combine(dir, $"{stem} ({i}){ext}");
            if (!File.Exists(c) && !Directory.Exists(c)) return c;
        }
    }

    // ---------- Actions ----------

    public static (bool, string) OpenOnPc(string? raw)
    {
        var path = Allowed(raw);
        if (path == null || (!File.Exists(path) && !Directory.Exists(path))) return (false, "That isn't there any more.");
        try
        {
            Process.Start(new ProcessStartInfo(path) { UseShellExecute = true })?.Dispose();
            Log.Info($"Opened {path} on the PC.");
            return (true, $"Opened {Path.GetFileName(path)} on the PC.");
        }
        catch (Exception ex) { return (false, $"Windows couldn't open it: {ex.Message}"); }
    }

    public static (bool, string) ShowInExplorer(string? raw)
    {
        var path = Allowed(raw);
        if (path == null) return (false, "That isn't visible to the phone.");
        try
        {
            Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{path}\"") { UseShellExecute = false })?.Dispose();
            return (true, "Shown in File Explorer on the PC.");
        }
        catch (Exception ex) { return (false, ex.Message); }
    }

    public static (bool, string) Mkdir(string? dirRaw, string? name)
    {
        var dir = Allowed(dirRaw);
        if (dir == null || !Directory.Exists(dir)) return (false, "That folder isn't there.");
        name = SafeName(name);
        if (name.Length == 0) return (false, "Give the folder a name.");
        var dest = FreeName(Path.Combine(dir, name));
        Directory.CreateDirectory(dest);
        return (true, $"Made {Path.GetFileName(dest)}.");
    }

    public static (bool, string) Rename(string? raw, string? newName)
    {
        var path = Allowed(raw);
        if (path == null || (!File.Exists(path) && !Directory.Exists(path))) return (false, "That isn't there any more.");
        newName = SafeName(newName);
        if (newName.Length == 0) return (false, "Give it a name.");
        var dest = Path.Combine(Path.GetDirectoryName(path)!, newName);
        if (dest.Equals(path, StringComparison.Ordinal)) return (true, "No change.");
        if (!dest.Equals(path, StringComparison.OrdinalIgnoreCase) && (File.Exists(dest) || Directory.Exists(dest)))
            return (false, $"Something called \"{newName}\" is already there. Nothing was replaced.");
        try
        {
            if (Directory.Exists(path)) Directory.Move(path, dest); else File.Move(path, dest);
            MoveLog.Add("rename", path, dest);
            return (true, $"Renamed to {newName}.");
        }
        catch (Exception ex) { return (false, $"It couldn't be renamed: {ex.Message}"); }
    }

    public static (bool, string) Move(List<string> paths, string? destRaw)
    {
        var dest = Allowed(destRaw);
        if (dest == null || !Directory.Exists(dest)) return (false, "That destination folder isn't there.");
        int moved = 0; var problems = new List<string>();
        foreach (var raw in paths)
        {
            var src = Allowed(raw);
            if (src == null || (!File.Exists(src) && !Directory.Exists(src))) { problems.Add($"{Path.GetFileName(raw)} isn't there"); continue; }
            if (IsUnder(dest, src)) { problems.Add($"{Path.GetFileName(src)} can't go inside itself"); continue; }
            var target = FreeName(Path.Combine(dest, Path.GetFileName(src)));
            try
            {
                if (Directory.Exists(src)) Directory.Move(src, target); else File.Move(src, target);
                MoveLog.Add("move", src, target);
                moved++;
            }
            catch (Exception ex) { problems.Add($"{Path.GetFileName(src)}: {ex.Message}"); }
        }
        var msg = $"Moved {moved} of {paths.Count}.";
        if (problems.Count > 0) msg += " " + string.Join("; ", problems.Take(3)) + ".";
        return (moved > 0, msg);
    }

    public static async Task<(bool, string)> Recycle(List<string> paths)
    {
        var ok = new List<string>();
        foreach (var raw in paths)
        {
            var p = Allowed(raw);
            if (p == null || (!File.Exists(p) && !Directory.Exists(p))) return (false, $"{Path.GetFileName(raw)} isn't there any more. Nothing was removed.");
            ok.Add(p);
        }
        var result = await Shell.Recycle(ok);
        if (result.Ok) Log.Info($"Sent to the Recycle Bin: {string.Join(", ", ok.Select(Path.GetFileName))}");
        return result;
    }

    // ---------- Search ----------

    /// <summary>Walks the folder (or every visible place) and streams matches as lines of JSON, with progress.</summary>
    public static async Task Search(HttpContext ctx, string? rootRaw, string? query)
    {
        ctx.Response.ContentType = "application/x-ndjson; charset=utf-8";
        var words = (query ?? "").Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        var roots = new List<string>();
        if (!string.IsNullOrWhiteSpace(rootRaw)) { if (Allowed(rootRaw) is string r) roots.Add(r); }
        else if (Config.Settings.VisibleFolders.Count > 0) roots.AddRange(Config.Settings.VisibleFolders.Where(Directory.Exists));
        else roots.AddRange(Monitor.Drives().Where(d => d.Ready && d.Kind != "network").Select(d => d.Path));

        var sw = Stopwatch.StartNew();
        int folders = 0, hits = 0;
        long lastProgress = 0;
        string current = "";
        var ct = ctx.RequestAborted;
        Interlocked.Increment(ref Awake.ActiveSearches);
        try
        {
            async Task Write(SearchLine line)
            {
                await ctx.Response.WriteAsync(JsonSerializer.Serialize(line, J.Default.SearchLine) + "\n", ct);
                await ctx.Response.Body.FlushAsync(ct);
            }
            if (words.Length == 0) { await Write(new SearchLine("done", null, null, false, 0, 0, null, 0, 0, 0, null, true)); return; }

            var queue = new Queue<string>(roots);
            var opts = new EnumerationOptions { IgnoreInaccessible = true, AttributesToSkip = FileAttributes.System | FileAttributes.ReparsePoint };
            await Task.Run(async () =>
            {
                while (queue.Count > 0 && !ct.IsCancellationRequested && hits < 500)
                {
                    var dir = queue.Dequeue();
                    if (Allowed(dir) == null) continue;
                    folders++;
                    current = dir;
                    IEnumerable<FileSystemInfo> items;
                    try { items = new DirectoryInfo(dir).EnumerateFileSystemInfos("*", opts).ToList(); }
                    catch { continue; }
                    foreach (var e in items)
                    {
                        bool isDir = (e.Attributes & FileAttributes.Directory) != 0;
                        if (isDir) queue.Enqueue(e.FullName);
                        if ((e.Attributes & FileAttributes.Hidden) != 0) continue;
                        if (words.All(w => e.Name.Contains(w, StringComparison.OrdinalIgnoreCase)))
                        {
                            hits++;
                            var en = ToEntry(e);
                            await Write(new SearchLine("hit", en.Path, en.Name, en.Dir, en.Size, en.Modified, en.Ext, folders, hits, sw.ElapsedMilliseconds, null, false));
                            if (hits >= 500) break;
                        }
                    }
                    if (sw.ElapsedMilliseconds - lastProgress > 250)
                    {
                        lastProgress = sw.ElapsedMilliseconds;
                        await Write(new SearchLine("progress", null, null, false, 0, 0, null, folders, hits, sw.ElapsedMilliseconds, current, false));
                    }
                }
            }, ct);
            await Write(new SearchLine("done", null, null, false, 0, 0, null, folders, hits, sw.ElapsedMilliseconds, hits >= 500 ? "Stopped at 500 matches" : null, true));
        }
        catch (OperationCanceledException) { }
        catch (IOException) { }
        finally { Interlocked.Decrement(ref Awake.ActiveSearches); }
    }
}

/// <summary>Every move and rename, so it can be undone (STANDARDS.md "Every move is logged and can be undone").</summary>
public static class MoveLog
{
    static readonly object Gate = new();
    static List<MoveLogEntry>? _list;
    static string FilePath => Paths.DataFile("move-log.json");

    static List<MoveLogEntry> Items()
    {
        if (_list != null) return _list;
        try { _list = File.Exists(FilePath) ? JsonSerializer.Deserialize(File.ReadAllText(FilePath), J.Default.ListMoveLogEntry) : null; } catch { }
        return _list ??= new List<MoveLogEntry>();
    }

    public static void Add(string kind, string from, string to)
    {
        lock (Gate)
        {
            var l = Items();
            l.Add(new MoveLogEntry { Kind = kind, From = from, To = to, Time = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() });
            if (l.Count > 1000) l.RemoveRange(0, l.Count - 1000);
            Save();
            Log.Info($"{(kind == "rename" ? "Renamed" : "Moved")} {from} → {to}");
        }
    }

    static void Save() => Paths.WriteAllTextSafe(FilePath, JsonSerializer.Serialize(Items(), J.Default.ListMoveLogEntry));

    public static List<MoveLogEntry> List() { lock (Gate) return Items().AsEnumerable().Reverse().Take(200).ToList(); }

    public static (bool, string) Undo(string? id)
    {
        lock (Gate)
        {
            var l = Items();
            var e = id == null ? l.LastOrDefault(x => !x.Undone) : l.FirstOrDefault(x => x.Id == id);
            if (e == null) return (false, "There's nothing to undo.");
            if (e.Undone) return (false, "That was already undone.");
            bool isDir = Directory.Exists(e.To);
            if (!isDir && !File.Exists(e.To)) return (false, $"{Path.GetFileName(e.To)} was moved or removed outside Tether, so this can't be undone.");
            if (File.Exists(e.From) || Directory.Exists(e.From)) return (false, $"Something called {Path.GetFileName(e.From)} is back in the old place, so undoing would replace it. Nothing was changed.");
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(e.From)!);
                if (isDir) Directory.Move(e.To, e.From); else File.Move(e.To, e.From);
                e.Undone = true;
                Save();
                Log.Info($"Undid: {e.To} → {e.From}");
                return (true, $"Put {Path.GetFileName(e.From)} back.");
            }
            catch (Exception ex) { return (false, $"It couldn't be put back: {ex.Message}"); }
        }
    }
}
