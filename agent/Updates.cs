using System.Diagnostics;
using System.IO.Compression;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text.Json;

namespace Tether.Agent;

/// <summary>
/// Updates the PC apps in the list, and Tether itself, from GitHub (app-standards UPDATES.md, kit 1.3).
///
/// An app can be updated when its program folder has an app-info.json (written by its release build):
/// it names the GitHub repo, the version, the program and how to ask it to close (quitArg, like
/// "--quit"). Tether downloads the release zip next to the app (&lt;AppParent&gt;\.update-tether), checks its
/// size and GitHub's SHA-256, unzips it, checks the new app-info.json, closes the app properly, and runs
/// the release's own apply-update.ps1, which swaps the App folder (putting the old one back if anything
/// fails) and opens the app again if it was open.
/// </summary>
public static class Updates
{
    public const string SelfId = "tether";

    sealed class State
    {
        public string Id = "", Name = "";
        // From app-info.json
        public string Folder = "", Exe = "", Repo = "", Installed = "", QuitArg = "", Asset = "-windows.zip";
        public string Reason = "";
        /// <summary>Program names that count as the app running wherever they run from (Electron portable apps).</summary>
        public List<string> Names = new();
        // From GitHub
        public string Latest = "", Notes = "", Page = "", AssetName = "", Url = "", Sha256 = "", CheckError = "";
        public long Size;
        public long CheckedAt;
        // The update in progress
        public string Phase = "idle"; // idle, downloading, checking, closing, installing, done, failed
        public string Step = "", Message = "";
        public long Received, Total, Started, FinishedAt;
        public readonly List<(long Ms, long Bytes)> Samples = new();
        public CancellationTokenSource? Cts;
    }

    static readonly object Gate = new();
    static readonly Dictionary<string, State> States = new();
    static readonly HttpClient Http = MakeHttp();
    static long _lastCheckAll;
    static bool _checking;

    static long Now => Environment.TickCount64;
    static long Epoch => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

    /// <summary>Tests: where "GitHub" is (TETHER_GITHUB=http://127.0.0.1:port).</summary>
    static string ApiBase => (Environment.GetEnvironmentVariable("TETHER_GITHUB") ?? "https://api.github.com").TrimEnd('/');

    /// <summary>Tests: shorter waits for apps to close.</summary>
    static int Secs(int normal) => Environment.GetEnvironmentVariable("TETHER_TEST_FAST") == "1" ? Math.Max(2, normal / 6) : normal;

    static HttpClient MakeHttp()
    {
        var h = new HttpClient(new SocketsHttpHandler { AllowAutoRedirect = true, MaxAutomaticRedirections = 5, ConnectTimeout = TimeSpan.FromSeconds(20) })
        { Timeout = Timeout.InfiniteTimeSpan };
        h.DefaultRequestHeaders.UserAgent.Add(new ProductInfoHeaderValue("Tether", Program.Version));
        return h;
    }

    // ------------------------------------------------------------------ what can be updated

    static string ResultFile(string id) => Path.Combine(Paths.Data, "updates", $"{id}-result.json");

    /// <summary>Reads app-info.json for each app in the list, and for Tether. Keeps download state.</summary>
    static void Refresh()
    {
        var wanted = new List<(string Id, string Name, string Exe)> { (SelfId, "Tether", Path.Combine(Paths.AppDir, "Tether.exe")) };
        foreach (var a in Config.Apps.OrderBy(a => a.Order))
        {
            var exe = a.Exe.Length > 0 ? a.Exe : a.Path;
            wanted.Add((a.Id, a.Name, exe));
        }
        lock (Gate)
        {
            foreach (var id in States.Keys.Where(k => wanted.All(w => w.Id != k)).ToList()) States.Remove(id);
            foreach (var (id, name, exe) in wanted)
            {
                if (!States.TryGetValue(id, out var s)) States[id] = s = new State { Id = id };
                s.Name = name;
                ReadInfo(s, exe);
            }
        }
    }

    static void ReadInfo(State s, string exe)
    {
        s.Reason = "";
        s.Folder = "";
        if (string.IsNullOrWhiteSpace(exe) || !exe.EndsWith(".exe", StringComparison.OrdinalIgnoreCase))
        {
            s.Reason = "Tether only knows its shortcut, not its program, so it can't tell which version it is.";
            return;
        }
        var folder = Path.GetDirectoryName(exe) ?? "";
        var infoFile = Path.Combine(folder, "app-info.json");
        if (!File.Exists(infoFile))
        {
            s.Reason = "It can't be updated from Tether yet: its folder has no app-info.json (see UPDATES.md in app-standards).";
            return;
        }
        try
        {
            using var doc = JsonDocument.Parse(File.ReadAllText(infoFile).TrimStart('\uFEFF'));
            var r = doc.RootElement;
            string Str(string k, string d = "") => r.TryGetProperty(k, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() ?? d : d;
            s.Folder = folder;
            s.Exe = Str("exe", Path.GetFileName(exe));
            s.Repo = Str("repo");
            s.Installed = Str("version");
            s.QuitArg = Str("quitArg");
            s.Asset = Str("windowsAsset", "-windows.zip");
            s.Names = r.TryGetProperty("processNames", out var pn) && pn.ValueKind == JsonValueKind.Array
                ? pn.EnumerateArray().Where(x => x.ValueKind == JsonValueKind.String).Select(x => Path.GetFileNameWithoutExtension(x.GetString() ?? "")).Where(x => x.Length > 0).ToList()
                : new List<string>();
            if (s.Repo.Length == 0 || s.Installed.Length == 0) s.Reason = "Its app-info.json doesn't say which GitHub repo or version it is.";
        }
        catch (Exception ex) { s.Reason = $"Its app-info.json couldn't be read: {ex.Message}"; }
    }

    public static List<UpdateDto> List()
    {
        Refresh();
        TakeSelfResult();
        // Check GitHub when the last check is over 6 hours old (each app's release list is one request).
        if (Now - _lastCheckAll > 6 * 3600_000 || _lastCheckAll == 0) _ = CheckAll(false);
        lock (Gate) return States.Values.Select(Dto).OrderBy(d => d.Id == SelfId ? 0 : 1).ToList();
    }

    public static async Task<(bool Ok, string Message)> CheckNow()
    {
        // A check already running (the automatic one) finishes first.
        for (int i = 0; i < 150 && _checking; i++) await Task.Delay(200);
        Refresh();
        bool allChecked;
        lock (Gate) allChecked = States.Values.Where(x => x.Reason.Length == 0).All(x => x.CheckedAt > 0);
        // GitHub allows 60 requests an hour without signing in: at most one full check a minute,
        // but an app nobody has checked yet (just added) is always checked.
        if (!(allChecked && Now - _lastCheckAll < 60_000 && _lastCheckAll != 0)) await CheckAll(true);
        lock (Gate)
        {
            int n = States.Values.Count(s => s.Reason.Length == 0 && Newer(s.Latest, s.Installed));
            return (true, n == 0 ? "Everything is up to date." : $"{n} update{(n == 1 ? "" : "s")} available.");
        }
    }

    static async Task CheckAll(bool manual)
    {
        if (_checking) return;
        _checking = true;
        _lastCheckAll = Now;
        try
        {
            List<State> list;
            lock (Gate) list = States.Values.Where(s => s.Reason.Length == 0 && s.Phase is "idle" or "done" or "failed").ToList();
            foreach (var group in list.GroupBy(s => s.Repo, StringComparer.OrdinalIgnoreCase))
            {
                try
                {
                    var (tag, page, notes, assets) = await Latest(group.Key);
                    foreach (var s in group)
                    {
                        var a = assets.FirstOrDefault(x => (x.Name ?? "").EndsWith(s.Asset, StringComparison.OrdinalIgnoreCase));
                        lock (Gate)
                        {
                            s.Latest = tag; s.Page = page; s.Notes = notes; s.CheckError = ""; s.CheckedAt = Epoch;
                            s.AssetName = a.Name ?? ""; s.Url = a.Url ?? ""; s.Size = a.Size; s.Sha256 = a.Sha ?? "";
                        }
                    }
                }
                catch (Exception ex)
                {
                    var msg = ex is HttpRequestException or TaskCanceledException ? $"GitHub couldn't be reached ({ex.Message})" : ex.Message;
                    lock (Gate) foreach (var s in group) s.CheckError = msg;
                }
            }
            int avail;
            lock (Gate) avail = States.Values.Count(s => s.Reason.Length == 0 && Newer(s.Latest, s.Installed));
            Log.Info(avail == 0 ? "Checked for app updates: everything is up to date." : $"Checked for app updates: {avail} available.");
        }
        finally { _checking = false; }
    }

    static async Task<(string Tag, string Page, string Notes, List<(string? Name, string? Url, long Size, string? Sha)> Assets)> Latest(string repo)
    {
        using var req = new HttpRequestMessage(HttpMethod.Get, $"{ApiBase}/repos/{repo}/releases/latest");
        req.Headers.Accept.ParseAdd("application/vnd.github+json");
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(25));
        using var res = await Http.SendAsync(req, cts.Token);
        if ((int)res.StatusCode is 403 or 429) throw new Exception("GitHub says to wait a while before asking again.");
        if ((int)res.StatusCode == 404) throw new Exception($"{repo} has no releases on GitHub.");
        res.EnsureSuccessStatusCode();
        using var doc = JsonDocument.Parse(await res.Content.ReadAsStringAsync(cts.Token));
        var r = doc.RootElement;
        string Str(JsonElement e, string k) => e.TryGetProperty(k, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() ?? "" : "";
        var assets = new List<(string?, string?, long, string?)>();
        if (r.TryGetProperty("assets", out var arr) && arr.ValueKind == JsonValueKind.Array)
            foreach (var a in arr.EnumerateArray())
            {
                var digest = Str(a, "digest");
                assets.Add((Str(a, "name"), Str(a, "browser_download_url"), a.TryGetProperty("size", out var sz) && sz.TryGetInt64(out var n) ? n : 0,
                    digest.StartsWith("sha256:") ? digest[7..].ToLowerInvariant() : null));
            }
        return (Str(r, "tag_name").TrimStart('v', 'V'), Str(r, "html_url"), Str(r, "body").Trim(), assets);
    }

    public static bool Newer(string a, string b)
    {
        if (a.Length == 0 || b.Length == 0 || b == "dev") return false;
        static int[] Parts(string v) => v.Split('.', '+', '-').Take(3).Select(x => int.TryParse(x, out var n) ? n : 0).Concat(new[] { 0, 0, 0 }).Take(3).ToArray();
        var x = Parts(a); var y = Parts(b);
        for (int i = 0; i < 3; i++) if (x[i] != y[i]) return x[i] > y[i];
        return false;
    }

    static List<Procs.Info> RunningFrom(string folder, List<string>? names = null) =>
        Procs.Snapshot().Where(p => p.Pid != Environment.ProcessId && Matches(p, folder, names)).ToList();

    static bool Matches(Procs.Info p, string folder, List<string>? names)
    {
        var prefix = folder.TrimEnd('\\') + "\\";
        if (p.Path != null && p.Path.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) return true;
        return names != null && names.Count > 0 && names.Contains(Path.GetFileNameWithoutExtension(p.Name), StringComparer.OrdinalIgnoreCase);
    }

    static UpdateDto Dto(State s)
    {
        long el = s.Started > 0 ? (s.FinishedAt > 0 ? s.FinishedAt : Now) - s.Started : 0;
        double bps = 0;
        if (s.Samples.Count >= 2)
        {
            var (t0, b0) = s.Samples[0]; var (t1, b1) = s.Samples[^1];
            bps = t1 > t0 ? (b1 - b0) * 1000.0 / (t1 - t0) : 0;
        }
        long left = s.Phase == "downloading" && bps > 0 && s.Total > 0 ? (long)((s.Total - s.Received) / bps * 1000) : -1;
        bool running = s.Folder.Length > 0 && s.Id != SelfId && RunningFromCached(s.Folder, s.Names);
        return new UpdateDto(s.Id, s.Name, s.Reason.Length == 0, s.Reason, s.Installed, s.Latest,
            s.Reason.Length == 0 && Newer(s.Latest, s.Installed) && s.Url.Length > 0, s.Size, s.Notes, s.Page, s.CheckedAt, s.CheckError,
            s.Phase, s.Step, s.Received, s.Total, el, left, Math.Round(bps), s.Message, running, s.QuitArg.Length > 0);
    }

    // Process lists are a little costly; the phone asks every 1.5 s.
    static long _procsAt;
    static List<Procs.Info> _procs = new();
    static bool RunningFromCached(string folder, List<string> names)
    {
        if (Now - _procsAt > 3000) { _procs = Procs.Snapshot(); _procsAt = Now; }
        return _procs.Any(p => Matches(p, folder, names));
    }

    // ------------------------------------------------------------------ updating

    public static (bool Ok, string Message) Start(string id, bool force, bool? reopen, bool fromPhone)
    {
        Refresh();
        State? s;
        lock (Gate)
        {
            if (!States.TryGetValue(id, out s)) return (false, "That app isn't in the list any more.");
            if (s.Reason.Length > 0) return (false, s.Reason);
            if (s.Phase is "downloading" or "checking" or "closing" or "installing") return (true, $"{s.Name} is already updating.");
            if (!Newer(s.Latest, s.Installed) || s.Url.Length == 0) return (false, $"{s.Name} {s.Installed} is the newest version.");
            s.Cts = new CancellationTokenSource();
            s.Phase = "downloading"; s.Step = "Downloading"; s.Message = "";
            s.Received = 0; s.Total = s.Size; s.Started = Now; s.FinishedAt = 0; s.Samples.Clear();
        }
        var st = s;
        _ = Task.Run(() => Run(st, force, reopen, fromPhone));
        Log.Info($"Updating {s.Name} {s.Installed} to {s.Latest}…");
        return (true, $"Updating {s.Name} to {s.Latest}…");
    }

    public static (bool Ok, string Message) Cancel(string id)
    {
        lock (Gate)
        {
            if (!States.TryGetValue(id, out var s) || s.Cts == null) return (true, "Nothing to stop.");
            if (s.Phase is not ("downloading" or "checking")) return (false, "It's already being put in place, so it can't be stopped now.");
            s.Cts.Cancel();
            return (true, "Stopping…");
        }
    }

    static void Set(State s, string phase, string step)
    {
        lock (Gate) { s.Phase = phase; s.Step = step; }
    }

    static void Finish(State s, bool ok, string message)
    {
        lock (Gate)
        {
            s.Phase = ok ? "done" : "failed";
            s.Step = "";
            s.Message = message;
            s.FinishedAt = Now;
            s.Cts = null;
        }
        if (ok) Log.Info(message); else Log.Warn($"{s.Name} wasn't updated: {message}");
    }

    static async Task Run(State s, bool force, bool? reopen, bool fromPhone)
    {
        var parent = Path.GetDirectoryName(s.Folder)!;
        var work = Path.Combine(parent, ".update-tether");
        var ct = s.Cts!.Token;
        try
        {
            // Tether itself: an update whose install couldn't start was kept, so use it again.
            if (s.Id == SelfId && ReadyStaged(work, s.Latest) is { } kept)
            {
                Set(s, "checking", "Using the update already downloaded");
                Log.Info($"Using Tether {s.Latest}, downloaded before.");
                await InstallSelfOrKeep(s, work, kept, fromPhone);
                return;
            }

            // ---- Download and check ----
            if (Directory.Exists(work)) Directory.Delete(work, true); // Tether's own working folder from an earlier try
            Directory.CreateDirectory(work);
            var zip = Path.Combine(work, s.AssetName);
            await Download(s, zip, ct);
            Set(s, "checking", "Checking the download");
            var len = new FileInfo(zip).Length;
            if (s.Size > 0 && len != s.Size) throw new Exception($"the download is {Mb(len)} but should be {Mb(s.Size)}, so it's incomplete");
            if (s.Sha256.Length > 0)
            {
                await using var f = File.OpenRead(zip);
                var got = Convert.ToHexString(await SHA256.HashDataAsync(f, ct)).ToLowerInvariant();
                if (got != s.Sha256) throw new Exception("the download doesn't match GitHub's fingerprint for it (it was damaged on the way)");
            }
            Set(s, "checking", "Unpacking");
            var staged = Unpack(zip, work, s, ct);
            File.Delete(zip);
            ct.ThrowIfCancellationRequested();

            if (s.Id == SelfId) { await InstallSelfOrKeep(s, work, staged, fromPhone); return; }

            // ---- Close the app properly ----
            var running = RunningFrom(s.Folder, s.Names);
            bool wasOpen = running.Count > 0;
            bool open = reopen ?? wasOpen;
            if (wasOpen)
            {
                Set(s, "closing", $"Closing {s.Name}");
                if (!await CloseApp(s, running, force))
                {
                    Finish(s, false, $"{s.Name} didn't close (it may be busy, or waiting for an answer on the PC). Close it there, or use Force update. Nothing was changed.");
                    Clean(work);
                    return;
                }
            }

            // ---- Swap, and open it again ----
            Set(s, "installing", "Putting the new version in place");
            var entry = Config.Apps.FirstOrDefault(a => a.Id == s.Id);
            var (ok, message) = await RunScript(work, s.Folder, staged, open ? s.Exe : "", open ? entry?.Args ?? "" : "", ResultFile(s.Id), Array.Empty<int>(), waitScript: true, names: s.Names);
            if (ok) Finish(s, true, $"Updated {s.Name} to {s.Latest}{(open ? " and opened it again" : "")}.");
            else Finish(s, false, message);
            Refresh();
            Apps.Poke();
            Clean(work);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            lock (Gate) { s.Phase = "idle"; s.Step = ""; s.Message = "Stopped. Nothing was changed."; s.Cts = null; }
            Log.Info($"Stopped updating {s.Name}.");
            Clean(work);
        }
        catch (Exception ex)
        {
            Finish(s, false, $"The update couldn't be finished: {ex.Message}. Nothing was changed.");
            Clean(work);
        }
    }

    static async Task Download(State s, string file, CancellationToken ct)
    {
        var part = file + ".part";
        using var req = new HttpRequestMessage(HttpMethod.Get, s.Url);
        req.Headers.Accept.ParseAdd("application/octet-stream");
        using var res = await Http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
        res.EnsureSuccessStatusCode();
        if (s.Total <= 0 && res.Content.Headers.ContentLength is long cl) lock (Gate) s.Total = cl;
        await using (var src = await res.Content.ReadAsStreamAsync(ct))
        await using (var dst = File.Create(part))
        {
            var buf = new byte[1 << 20];
            long got = 0, lastSample = 0;
            while (true)
            {
                // Stops with an error if nothing arrives for 30 seconds.
                using var stall = CancellationTokenSource.CreateLinkedTokenSource(ct);
                stall.CancelAfter(TimeSpan.FromSeconds(30));
                int n;
                try { n = await src.ReadAsync(buf, stall.Token); }
                catch (OperationCanceledException) when (!ct.IsCancellationRequested) { throw new Exception("nothing has arrived for 30 seconds"); }
                if (n == 0) break;
                await dst.WriteAsync(buf.AsMemory(0, n), ct);
                got += n;
                if (Now - lastSample >= 250)
                {
                    lastSample = Now;
                    lock (Gate)
                    {
                        s.Received = got;
                        s.Samples.Add((Now, got));
                        while (s.Samples.Count > 2 && Now - s.Samples[0].Ms > 5000) s.Samples.RemoveAt(0);
                    }
                }
            }
            lock (Gate) s.Received = got;
        }
        File.Move(part, file, overwrite: true);
    }

    /// <summary>Unzips into work\unzipped, checks it, and moves the folder holding app-info.json to work\App.</summary>
    static string Unpack(string zip, string work, State s, CancellationToken ct)
    {
        var outDir = Path.GetFullPath(Path.Combine(work, "unzipped"));
        using (var archive = ZipFile.OpenRead(zip))
        {
            foreach (var e in archive.Entries)
            {
                ct.ThrowIfCancellationRequested();
                var dest = Path.GetFullPath(Path.Combine(outDir, e.FullName));
                if (!dest.StartsWith(outDir + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)) throw new Exception($"the download has a file outside its folder ({e.FullName})");
                if (e.FullName.EndsWith('/') || e.FullName.EndsWith('\\')) { Directory.CreateDirectory(dest); continue; }
                Directory.CreateDirectory(Path.GetDirectoryName(dest)!);
                e.ExtractToFile(dest, overwrite: true);
            }
        }
        var info = Directory.EnumerateFiles(outDir, "app-info.json", SearchOption.AllDirectories).OrderBy(p => p.Length).FirstOrDefault()
            ?? throw new Exception("the download has no app-info.json");
        var newApp = Path.GetDirectoryName(info)!;
        using (var doc = JsonDocument.Parse(File.ReadAllText(info).TrimStart('\uFEFF')))
        {
            var v = doc.RootElement.TryGetProperty("version", out var ve) ? ve.GetString() ?? "" : "";
            if (v != s.Latest) throw new Exception($"the download says it's version {v}, not {s.Latest}");
        }
        if (!File.Exists(Path.Combine(newApp, s.Exe))) throw new Exception($"{s.Exe} is missing from the download");
        if (!File.Exists(Path.Combine(newApp, "apply-update.ps1"))) throw new Exception("apply-update.ps1 is missing from the download");
        var staged = Path.Combine(work, "App");
        Directory.Move(newApp, staged);
        try { Directory.Delete(outDir, true); } catch { }
        return staged;
    }

    /// <summary>"App.exe --quit" first (it closes properly, even from the tray), then its windows, then (Force) ending it.</summary>
    static async Task<bool> CloseApp(State s, List<Procs.Info> running, bool force)
    {
        async Task<bool> Gone(int seconds)
        {
            for (int i = 0; i < seconds * 2; i++)
            {
                if (RunningFrom(s.Folder, s.Names).Count == 0) return true;
                await Task.Delay(500);
            }
            return RunningFrom(s.Folder, s.Names).Count == 0;
        }
        if (s.QuitArg.Length > 0)
        {
            try
            {
                using var q = Process.Start(new ProcessStartInfo(Path.Combine(s.Folder, s.Exe), s.QuitArg) { UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = s.Folder });
                q?.WaitForExit(15000);
            }
            catch (Exception ex) { Log.Warn($"{s.Name} {s.QuitArg} didn't run: {ex.Message}"); }
            if (await Gone(Secs(30))) return true;
        }
        Windows.AskToClose(RunningFrom(s.Folder, s.Names).Select(p => p.Pid).ToList());
        if (await Gone(Secs(20))) return true;
        if (!force) return false;
        foreach (var p in RunningFrom(s.Folder, s.Names))
        {
            try { using var pr = Process.GetProcessById(p.Pid); pr.Kill(entireProcessTree: true); } catch { }
        }
        Log.Info($"Forced {s.Name} to close for its update.");
        return await Gone(10);
    }

    /// <summary>Runs the release's apply-update.ps1 (copied out of the new folder, which it moves).</summary>
    static async Task<(bool Ok, string Message)> RunScript(string work, string target, string staged, string start, string startArgs,
        string result, int[] waitPids, bool waitScript, List<string>? names = null)
    {
        var script = Path.Combine(work, "apply-update.ps1");
        File.Copy(Path.Combine(staged, "apply-update.ps1"), script, overwrite: true);
        Directory.CreateDirectory(Path.GetDirectoryName(result)!);
        if (File.Exists(result)) File.Delete(result);
        var psi = new ProcessStartInfo("powershell.exe") { UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = Path.GetDirectoryName(target)! };
        foreach (var a in new[] { "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden", "-File", script, "-Target", target, "-Staged", staged, "-Result", result })
            psi.ArgumentList.Add(a);
        if (start.Length > 0) { psi.ArgumentList.Add("-Start"); psi.ArgumentList.Add(start); }
        if (startArgs.Length > 0) { psi.ArgumentList.Add("-StartArgs"); psi.ArgumentList.Add(startArgs); }
        if (waitPids.Length > 0) { psi.ArgumentList.Add("-WaitPid"); psi.ArgumentList.Add(string.Join(",", waitPids)); }
        if (names is { Count: > 0 }) { psi.ArgumentList.Add("-ProcessNames"); psi.ArgumentList.Add(string.Join(",", names)); }
        using var p = Process.Start(psi) ?? throw new Exception("PowerShell couldn't be started");
        if (!waitScript) return (true, "");
        var done = await Task.Run(() => p.WaitForExit(240_000));
        if (!done) return (false, "Putting the new version in place took too long. The log in .update-tether says where it got to.");
        return ReadResult(result) ?? (false, "The update script finished without saying what happened.");
    }

    static (bool Ok, string Message)? ReadResult(string file)
    {
        try
        {
            if (!File.Exists(file)) return null;
            using var doc = JsonDocument.Parse(File.ReadAllText(file).TrimStart('\uFEFF'));
            var r = doc.RootElement;
            bool ok = r.TryGetProperty("ok", out var o) && o.ValueKind == JsonValueKind.True;
            var msg = r.TryGetProperty("message", out var m) ? m.GetString() ?? "" : "";
            return (ok, msg);
        }
        catch { return null; }
    }

    // ------------------------------------------------------------------ Tether itself

    /// <summary>
    /// Tether can't swap its own folder while it runs: it starts apply-update.ps1 (which waits for the
    /// helper and the window to close), closes the window, and quits. The new helper starts afterwards
    /// and reads the result. The phone loses the connection for a few seconds and reconnects.
    /// </summary>
    static async Task InstallSelf(State s, string work, string staged, bool fromPhone)
    {
        // Another app that's being closed or swapped right now is left to finish: cutting it off could
        // leave that app half-updated. (Downloads are stopped below, once the install has started.)
        for (int i = 0; i < 300; i++)
        {
            var swapping = OthersIn("closing", "installing");
            if (swapping.Count == 0) break;
            Set(s, "installing", $"Waiting for {string.Join(", ", swapping)} to finish updating");
            await Task.Delay(1000);
        }
        if (OthersIn("closing", "installing") is { Count: > 0 } still)
            throw new Exception($"{string.Join(", ", still)} is still updating. Try again once it has finished");

        Set(s, "installing", "Restarting Tether on the PC");
        var windows = RunningFrom(Paths.AppDir).Select(p => p.Pid).ToArray();
        // Quit only once the install has started (UPDATES.md): if the script can't be started, this
        // throws, Run shows the error, and Tether and its jobs keep running.
        await RunScript(work, Paths.AppDir, staged, "Tether.exe", fromPhone ? "--startup" : "", ResultFile(SelfId),
            windows.Append(Environment.ProcessId).ToArray(), waitScript: false);
        Log.Info($"Installing Tether {s.Latest}: Tether closes now and starts again in a few seconds.");
        // It has started: stop other apps' downloads the normal way ("Stopped. Nothing was changed.").
        foreach (var id in OthersBusyIds()) Cancel(id);
        // Let the phone see "restarting" before the connection drops.
        await Task.Delay(1500);
        Windows.AskToClose(windows);
        await Task.Delay(2000);
        foreach (var pid in RunningFrom(Paths.AppDir).Select(p => p.Pid))
        {
            try { using var pr = Process.GetProcessById(pid); pr.Kill(); } catch { }
        }
        Program.Quit();
    }

    /// <summary>
    /// Updates Tether itself. If the install couldn't start, Tether keeps running, shows why, and keeps
    /// the download, so pressing Update again installs it without downloading it a second time (kit 1.3).
    /// </summary>
    static async Task InstallSelfOrKeep(State s, string work, string staged, bool fromPhone)
    {
        try
        {
            await InstallSelf(s, work, staged, fromPhone);
        }
        catch (Exception ex)
        {
            bool kept = KeepForRetry(work, staged, s.Latest);
            Finish(s, false, $"Tether couldn't restart to update: {ex.Message.TrimEnd('.')}. Nothing was changed, and Tether keeps running. "
                + (kept ? $"{s.Latest} stays downloaded: press Update to try again." : "Press Update to try again."));
        }
    }

    const string ReadyMark = "ready-version.txt";

    /// <summary>Marks a downloaded, checked update of Tether as ready to install again. False if its files are gone.</summary>
    internal static bool KeepForRetry(string work, string staged, string version)
    {
        try
        {
            if (!File.Exists(Path.Combine(staged, "Tether.exe")) || !File.Exists(Path.Combine(staged, "apply-update.ps1"))) return false;
            File.WriteAllText(Path.Combine(work, ReadyMark), version);
            return true;
        }
        catch { return false; }
    }

    /// <summary>The kept update's App folder, if one for this version is there with its files; otherwise null.</summary>
    internal static string? ReadyStaged(string work, string version)
    {
        try
        {
            var mark = Path.Combine(work, ReadyMark);
            var staged = Path.Combine(work, "App");
            if (!File.Exists(mark) || File.ReadAllText(mark).Trim() != version) return null;
            return File.Exists(Path.Combine(staged, "Tether.exe")) && File.Exists(Path.Combine(staged, "apply-update.ps1")) ? staged : null;
        }
        catch { return null; }
    }

    static List<string> OthersIn(params string[] phases)
    {
        lock (Gate) return States.Values.Where(x => x.Id != SelfId && phases.Contains(x.Phase)).Select(x => x.Name).ToList();
    }

    static List<string> OthersBusyIds()
    {
        lock (Gate) return States.Values.Where(x => x.Id != SelfId && x.Cts != null).Select(x => x.Id).ToList();
    }

    /// <summary>After Tether restarts from an update: what happened, shown for ten minutes.</summary>
    static void TakeSelfResult()
    {
        var file = ResultFile(SelfId);
        var r = ReadResult(file);
        if (r == null) return;
        try { File.Delete(file); } catch { }
        lock (Gate)
        {
            if (!States.TryGetValue(SelfId, out var s)) return;
            s.Phase = r.Value.Ok ? "done" : "failed";
            s.Message = r.Value.Ok ? $"Updated Tether on the PC to {Program.Version}." : r.Value.Message;
            s.Started = Now; s.FinishedAt = Now;
        }
        Log.Info(r.Value.Ok ? $"Tether updated to {Program.Version}." : $"The Tether update didn't finish: {r.Value.Message}");
        Clean(Path.Combine(Path.GetDirectoryName(Paths.AppDir)!, ".update-tether"));
    }

    /// <summary>
    /// Two minutes after start-up: tidies what an update left beside the program folder. Not straight away:
    /// apply-update.ps1 may still need App.old to put the old version back if this one dies early.
    /// </summary>
    public static void TidyOnStart() => _ = Task.Run(async () =>
    {
        await Task.Delay(TimeSpan.FromMinutes(2));
        try
        {
            TakeSelfResult();
            var parent = Path.GetDirectoryName(Paths.AppDir)!;
            var app = Path.GetFileName(Paths.AppDir);
            foreach (var d in Directory.EnumerateDirectories(parent))
            {
                var n = Path.GetFileName(d);
                // Old program files from an update, kept until now in case they were needed.
                if (n.Equals(app + ".failed", StringComparison.OrdinalIgnoreCase) || n.StartsWith(app + ".old", StringComparison.OrdinalIgnoreCase))
                    try { Directory.Delete(d, true); } catch { }
            }
        }
        catch { }
    });

    static void Clean(string work)
    {
        try
        {
            if (!Directory.Exists(work)) return;
            foreach (var e in Directory.EnumerateFileSystemEntries(work))
            {
                if (Path.GetFileName(e) == "update.log") continue;
                try { if (Directory.Exists(e)) Directory.Delete(e, true); else File.Delete(e); } catch { }
            }
        }
        catch { }
    }

    static string Mb(long b) => $"{b / 1048576.0:0.0} MB";
}
