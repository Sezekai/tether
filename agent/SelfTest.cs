using System.Diagnostics;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;

namespace Tether.Agent;

/// <summary>
/// Tether.exe --selftest: starts the real helper and drives it over the network the way the
/// phone does (pair, apps, system, files, clipboard). Writes logs\agent-selftest.txt. Used by CI.
/// </summary>
public static class SelfTest
{
    static readonly StringBuilder Report = new();
    static int _fail, _warn;

    static void Pass(string what) { Report.AppendLine($"PASS  {what}"); Log.Info($"Self-test: {what}"); }
    static void Fail(string what) { Report.AppendLine($"FAIL  {what}"); Log.Error($"Self-test failed: {what}"); _fail++; }
    static void Warn(string what) { Report.AppendLine($"WARN  {what}"); Log.Warn($"Self-test: {what}"); _warn++; }

    public static int Run()
    {
        var sw = Stopwatch.StartNew();
        try { RunAsync().GetAwaiter().GetResult(); }
        catch (Exception ex) { Fail($"crashed: {ex}"); }
        Report.AppendLine($"\n{(_fail == 0 ? "PASSED" : "FAILED")}: {_fail} failed, {_warn} warnings, took {sw.Elapsed.TotalSeconds:0.0} s");
        var text = Report.ToString();
        File.WriteAllText(Path.Combine(Paths.Logs, "agent-selftest.txt"), text);
        Console.WriteLine(text);
        Server.Stop();
        return _fail == 0 ? 0 : 1;
    }

    static async Task RunAsync()
    {
        Config.Load();
        Config.Settings.FirstRunDone = true;
        int port = Config.Settings.Port;
        Config.WriteLocalFile(port);
        Tray.Start();
        Server.Start(port);
        Apps.Start();
        Discover.Start();
        Awake.Start();
        Monitor.Start();
        Pass($"started (version {Program.Version}, port {port})");

        var baseUrl = $"http://127.0.0.1:{port}";
        using var http = new HttpClient { BaseAddress = new Uri(baseUrl), Timeout = TimeSpan.FromSeconds(60) };

        // Hello and pairing
        var hello = JsonSerializer.Deserialize(await http.GetStringAsync("/hello"), J.Default.HelloDto)!;
        if (hello.App == "tether") Pass($"/hello answers as {hello.Name}"); else Fail("/hello");

        var noAuth = await http.GetAsync("/apps");
        if ((int)noAuth.StatusCode == 401) Pass("calls without a token are refused"); else Fail($"calls without a token got {(int)noAuth.StatusCode}");

        var local = new HttpClient { BaseAddress = new Uri(baseUrl) };
        local.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", Config.LocalToken);
        var code = JsonSerializer.Deserialize(await (await local.PostAsync("/local/pair-code", null)).Content.ReadAsStringAsync(), J.Default.PairCodeDto)!;
        var wrong = await http.PostAsync("/pair", Json(new PairRequest("000000" == code.Code ? "111111" : "000000", "Test phone"), J.Default.PairRequest));
        if ((int)wrong.StatusCode == 403) Pass("a wrong pairing code is refused"); else Fail("wrong pairing code accepted");
        var pairResp = await http.PostAsync("/pair", Json(new PairRequest(code.Code, "Test phone"), J.Default.PairRequest));
        var pair = JsonSerializer.Deserialize(await pairResp.Content.ReadAsStringAsync(), J.Default.PairResult);
        if (pair?.Token is { Length: > 20 }) Pass($"paired a phone (MACs: {string.Join(", ", pair.Macs)})"); else { Fail("pairing"); return; }
        http.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", pair.Token);

        var localOnly = await http.PostAsync("/local/pair-code", null);
        if ((int)localOnly.StatusCode == 403) Pass("the phone can't use PC-only actions"); else Fail("phone reached a PC-only action");

        var info = JsonSerializer.Deserialize(await http.GetStringAsync("/info"), J.Default.InfoDto)!;
        if (info.Devices.Count == 1) Pass($"/info lists the paired phone; keeping awake: {info.KeepingAwake} ({info.KeepAwakeReason})"); else Fail("/info devices");

        // Apps: add Notepad, open it, wait until ready, close it.
        var notepad = new[] { Path.Combine(Environment.SystemDirectory, "notepad.exe"), Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "notepad.exe") }.FirstOrDefault(File.Exists);
        if (notepad != null)
        {
            var phoneAdd = await http.PostAsync("/apps", Json(new AppEditDto(null, "Notepad", notepad, "", "", "window", 0, "running", 0), J.Default.AppEditDto));
            if ((int)phoneAdd.StatusCode == 400) Pass("the phone can't add a program that isn't in the Start menu"); else Warn("phone added a program from outside the Start menu (it may be listed there)");
            var add = await local.PostAsync("/apps", Json(new AppEditDto(null, "Notepad", notepad, "", "", "window", 0, "running", 0), J.Default.AppEditDto));
            var apps = JsonSerializer.Deserialize(await http.GetStringAsync("/apps"), J.Default.ListAppDto)!;
            var np = apps.FirstOrDefault(a => a.Name == "Notepad");
            if (add.IsSuccessStatusCode && np != null) Pass("added Notepad from the PC window"); else { Fail("adding an app"); }
            if (np != null)
            {
                var icon = await http.GetAsync($"/apps/{np.Id}/icon");
                if (icon.IsSuccessStatusCode) Pass($"app icon ({(await icon.Content.ReadAsByteArrayAsync()).Length} bytes)"); else Warn("no app icon");
                var open = await http.PostAsync($"/apps/{np.Id}/open", null);
                if (open.IsSuccessStatusCode) Pass("asked Notepad to open"); else Fail($"open: {await open.Content.ReadAsStringAsync()}");
                string state = "", seen = "";
                for (int i = 0; i < 60; i++)
                {
                    await Task.Delay(500);
                    var a = JsonSerializer.Deserialize(await http.GetStringAsync("/apps"), J.Default.ListAppDto)!.First(x => x.Id == np.Id);
                    state = a.State;
                    if (a.Launch != null) seen += $"{a.Launch.Step} {a.Launch.Pct}% · ";
                    if (state is "ready") break;
                }
                if (state == "ready") Pass($"Notepad became ready ({seen.TrimEnd(' ', '·')})"); else Warn($"Notepad ended as \"{state}\" ({seen})");
                var close = await http.PostAsync($"/apps/{np.Id}/close", Json(new CloseRequest(false), J.Default.CloseRequest));
                for (int i = 0; i < 20 && state != "closed"; i++)
                {
                    await Task.Delay(500);
                    state = JsonSerializer.Deserialize(await http.GetStringAsync("/apps"), J.Default.ListAppDto)!.First(x => x.Id == np.Id).State;
                }
                if (state != "closed") { await http.PostAsync($"/apps/{np.Id}/close", Json(new CloseRequest(true), J.Default.CloseRequest)); Warn("Notepad needed a force close"); }
                else Pass("Notepad closed when asked");
                if ((await http.DeleteAsync($"/apps/{np.Id}")).IsSuccessStatusCode) Pass("removed Notepad from the list"); else Fail("removing an app");
            }
        }
        else Warn("Notepad isn't on this machine; skipped the open/close test");

        var start = await http.GetAsync("/startmenu");
        if (start.IsSuccessStatusCode) Pass($"Start menu list ({JsonSerializer.Deserialize(await start.Content.ReadAsStringAsync(), J.Default.ListStartMenuItem)!.Count} programs)"); else Warn("Start menu list");

        // System and processes
        var sys1 = JsonSerializer.Deserialize(await http.GetStringAsync("/system"), J.Default.SystemDto)!;
        await Task.Delay(2200);
        var sys = JsonSerializer.Deserialize(await http.GetStringAsync("/system"), J.Default.SystemDto)!;
        if (sys.RamTotalMb > 0 && sys.CpuHistory.Count >= 1) Pass($"system: {sys.CpuName}, CPU {sys.Cpu}%, RAM {sys.RamUsedMb:0}/{sys.RamTotalMb:0} MB, GPU {(sys.Gpu == null ? "none" : sys.Gpu.Name)}, {sys.Drives.Count} drives, history {sys.CpuHistory.Count}");
        else Fail("system readings");
        var procs = JsonSerializer.Deserialize(await http.GetStringAsync("/processes"), J.Default.ListProcDto)!;
        if (procs.Count > 10) Pass($"processes: {procs.Count}, {procs.Count(p => p.Protected)} protected"); else Fail("process list");
        var lsass = procs.FirstOrDefault(p => p.Name.Equals("lsass", StringComparison.OrdinalIgnoreCase) || p.Name.Equals("csrss", StringComparison.OrdinalIgnoreCase));
        if (lsass != null)
        {
            var end = await http.PostAsync($"/processes/{lsass.Pid}/end", Json(new EndRequest(true), J.Default.EndRequest));
            if (!end.IsSuccessStatusCode) Pass($"Windows' own {lsass.Name} can't be ended"); else Fail("a Windows process was ended!");
        }

        // Files: make a playground, show only it, then exercise every action.
        var play = Path.Combine(Paths.Root, "selftest-files");
        if (Directory.Exists(play)) Directory.Delete(play, true);
        Directory.CreateDirectory(Path.Combine(play, "Folder A"));
        var rgba = new byte[64 * 64 * 4];
        for (int i = 0; i < 64 * 64; i++) { rgba[i * 4] = (byte)(i % 64 * 4); rgba[i * 4 + 1] = 120; rgba[i * 4 + 2] = 220; rgba[i * 4 + 3] = 255; }
        File.WriteAllBytes(Path.Combine(play, "picture.png"), Png.Encode(rgba, 64, 64));
        File.WriteAllText(Path.Combine(play, "notes.txt"), "Hello from Tether.");
        await local.PostAsync("/settings", Json(new SettingsPatch(null, null, null, null, new List<string> { play }, null), J.Default.SettingsPatch));

        var outside = await http.GetAsync($"/files/list?path={Uri.EscapeDataString(Environment.SystemDirectory)}");
        if ((int)outside.StatusCode == 404) Pass("folders outside the visible ones are refused"); else Fail("an invisible folder was listed");
        var folder = JsonSerializer.Deserialize(await http.GetStringAsync($"/files/list?path={Uri.EscapeDataString(play)}"), J.Default.FolderDto)!;
        if (folder.Entries.Count == 3 && folder.Entries[0].Dir) Pass("listed a folder (folders first)"); else Fail($"listing: {folder.Entries.Count} entries");

        var up = new ByteArrayContent(Encoding.UTF8.GetBytes(new string('x', 300_000)));
        var upResp = await http.PostAsync($"/files/upload?dir={Uri.EscapeDataString(play)}&name=notes.txt", up);
        var upEntry = JsonSerializer.Deserialize(await upResp.Content.ReadAsStringAsync(), J.Default.FileEntry);
        if (upEntry?.Name == "notes (2).txt") Pass("a file from the phone never overwrites: saved as \"notes (2).txt\""); else Fail($"upload: {upEntry?.Name}");

        var raw = await http.GetByteArrayAsync($"/files/raw?path={Uri.EscapeDataString(Path.Combine(play, "notes (2).txt"))}");
        if (raw.Length == 300_000) Pass("copied a file to the phone"); else Fail($"download length {raw.Length}");
        var rangeReq = new HttpRequestMessage(HttpMethod.Get, $"/files/raw?path={Uri.EscapeDataString(Path.Combine(play, "notes.txt"))}");
        rangeReq.Headers.Range = new RangeHeaderValue(6, 9);
        var rangeResp = await http.SendAsync(rangeReq);
        var part = await rangeResp.Content.ReadAsStringAsync();
        if ((int)rangeResp.StatusCode == 206 && part == "from") Pass("byte ranges work (for video scrubbing and resuming)"); else Fail($"range: {(int)rangeResp.StatusCode} \"{part}\"");

        var thumb = await http.GetAsync($"/files/thumb?path={Uri.EscapeDataString(Path.Combine(play, "picture.png"))}&size=96");
        if (thumb.IsSuccessStatusCode) Pass($"thumbnail ({(await thumb.Content.ReadAsByteArrayAsync()).Length} bytes)"); else Warn("no thumbnail (Windows may not make them on this machine)");

        var ren = await http.PostAsync("/files/rename", Json(new RenameRequest(Path.Combine(play, "notes.txt"), "renamed.txt"), J.Default.RenameRequest));
        var clash = await http.PostAsync("/files/rename", Json(new RenameRequest(Path.Combine(play, "renamed.txt"), "picture.png"), J.Default.RenameRequest));
        if (ren.IsSuccessStatusCode && !clash.IsSuccessStatusCode && File.Exists(Path.Combine(play, "picture.png"))) Pass("rename works, and never replaces a file"); else Fail("rename");
        var mv = await http.PostAsync("/files/move", Json(new MoveRequest(new List<string> { Path.Combine(play, "renamed.txt") }, Path.Combine(play, "Folder A")), J.Default.MoveRequest));
        var undo = await http.PostAsync("/files/undo", Json(new UndoRequest(null), J.Default.UndoRequest));
        if (mv.IsSuccessStatusCode && undo.IsSuccessStatusCode && File.Exists(Path.Combine(play, "renamed.txt"))) Pass("move, then undo, put the file back"); else Fail("move/undo");
        var mk = await http.PostAsync("/files/mkdir", Json(new MkdirRequest(play, "Folder A"), J.Default.MkdirRequest));
        if (mk.IsSuccessStatusCode && Directory.Exists(Path.Combine(play, "Folder A (2)"))) Pass("new folder gets a free name"); else Fail("mkdir");

        var search = await http.GetStringAsync($"/files/search?q=picture");
        var lines = search.Split('\n', StringSplitOptions.RemoveEmptyEntries).Select(l => JsonSerializer.Deserialize(l, J.Default.SearchLine)!).ToList();
        if (lines.Any(l => l.Type == "hit" && l.Name == "picture.png") && lines.Last().Done) Pass($"search found picture.png ({lines.Last().Folders} folders, {lines.Last().ElapsedMs} ms)"); else Fail("search");

        var rec = await http.PostAsync("/files/recycle", Json(new PathsRequest(new List<string> { Path.Combine(play, "notes (2).txt") }), J.Default.PathsRequest));
        if (rec.IsSuccessStatusCode && !File.Exists(Path.Combine(play, "notes (2).txt"))) Pass("sent a file to the Recycle Bin");
        else Warn($"Recycle Bin: {await rec.Content.ReadAsStringAsync()}");

        // Clipboard
        var clipSet = await http.PostAsync("/clipboard/text", Json(new TextRequest("Tether clipboard test"), J.Default.TextRequest));
        var clip = JsonSerializer.Deserialize(await http.GetStringAsync("/clipboard"), J.Default.ClipboardDto)!;
        if (clipSet.IsSuccessStatusCode && clip.Text == "Tether clipboard test") Pass("clipboard text both ways"); else Warn($"clipboard: {clip.Kind} \"{clip.Text}\"");
        var img = await http.PostAsync("/clipboard/image?w=64&h=64", new ByteArrayContent(rgba));
        var clipImg = await http.GetAsync("/clipboard/image");
        if (img.IsSuccessStatusCode && clipImg.IsSuccessStatusCode) Pass("clipboard picture both ways"); else Warn("clipboard picture");

        var badUrl = await http.PostAsync("/open-url", Json(new UrlRequest("file:///C:/Windows/System32/cmd.exe"), J.Default.UrlRequest));
        if (!badUrl.IsSuccessStatusCode) Pass("only web links can be opened on the PC"); else Fail("a non-web link was opened");

        KeptUpdateTest();
        await FindTest(http, local);
        await UpdateTest(http, local);

        var forget = await http.DeleteAsync("/devices/me");
        var after = await http.GetAsync("/info");
        if (forget.IsSuccessStatusCode && (int)after.StatusCode == 401) Pass("a phone can forget itself, and its token stops working"); else Fail("forget phone");

        var log = await local.GetStringAsync("/log?since=0");
        if (log.Length > 50) Pass("the log is readable"); else Fail("log");
        try { Directory.Delete(play, true); } catch { }
    }

    /// <summary>
    /// Updating an app from the phone: a fake app (a copy of ping.exe with an app-info.json saying 1.0.0)
    /// and a stand-in for GitHub offering 1.1.0. While the app runs and can't be asked to close, the
    /// update must stop without changing anything; Force update must then put 1.1.0 in place.
    /// </summary>
    /// <summary>Following an app whose folder carries its version (Claude), and finding new and moved apps.</summary>
    /// <summary>Tether's own update that couldn't start is kept for the next try, for that version only.</summary>
    static void KeptUpdateTest()
    {
        var work = Path.Combine(Path.GetTempPath(), "tether-kept-" + Guid.NewGuid().ToString("N")[..6]);
        try
        {
            var staged = Path.Combine(work, "App");
            Directory.CreateDirectory(staged);
            File.WriteAllText(Path.Combine(staged, "Tether.exe"), "x");
            bool noScript = !Updates.KeepForRetry(work, staged, "9.9.9");
            File.WriteAllText(Path.Combine(staged, "apply-update.ps1"), "x");
            bool kept = Updates.KeepForRetry(work, staged, "9.9.9");
            if (noScript && kept && Updates.ReadyStaged(work, "9.9.9") == staged && Updates.ReadyStaged(work, "9.9.10") == null)
                Pass("a Tether update that couldn't start stays downloaded for the next try (that version only)");
            else Fail("keeping a Tether update that couldn't start");
            File.Delete(Path.Combine(staged, "Tether.exe"));
            if (Updates.ReadyStaged(work, "9.9.9") == null) Pass("a kept update whose files are gone is downloaded again");
            else Fail("a kept update with missing files was used");
        }
        finally { try { Directory.Delete(work, true); } catch { } }
    }

    static async Task FindTest(HttpClient http, HttpClient local)
    {
        if (Versioned.Same(@"C:\Program Files\WindowsApps\Claude_1.0.1.0_x64__pzs8sxrjxfjjc\app\claude.exe", @"C:\Program Files\WindowsApps\Claude_1.3.12.0_x64__pzs8sxrjxfjjc\app\claude.exe")
            && Versioned.Same(@"C:\Users\x\AppData\Local\AnthropicClaude\app-0.9.3\claude.exe", @"C:\Users\x\AppData\Local\AnthropicClaude\app-0.14.10\claude.exe")
            && !Versioned.Same(@"E:\Pictures\Docket\App\Docket.exe", @"E:\Pictures\Orbit\App\Orbit.exe"))
            Pass("a program in a version-numbered folder counts as the same app after an update");
        else Fail("comparing programs across version folders");

        var tmp = Path.Combine(Path.GetTempPath(), "tether-find-" + Guid.NewGuid().ToString("N")[..6]);
        try
        {
            var vend = Path.Combine(tmp, "Vendor");
            Directory.CreateDirectory(Path.Combine(vend, "app-2.10.0"));
            Directory.CreateDirectory(Path.Combine(vend, "app-2.9.1"));
            File.WriteAllText(Path.Combine(vend, "app-2.10.0", "vend.exe"), "x");
            File.WriteAllText(Path.Combine(vend, "app-2.9.1", "vend.exe"), "x");
            var healed = Versioned.Heal(Path.Combine(vend, "app-1.0.0", "vend.exe"));
            if (healed != null && healed.Contains("app-2.10.0")) Pass("an app that moved to a newer version's folder is followed to the newest one");
            else Fail($"following a moved app: got {healed ?? "nothing"}");

            // A new app with app-info.json, as every app built to the updates kit has.
            var apps = Path.Combine(tmp, "Apps");
            var orbit = Path.Combine(apps, "Orbit", "App");
            Directory.CreateDirectory(orbit);
            File.Copy(Path.Combine(Environment.SystemDirectory, "PING.EXE"), Path.Combine(orbit, "OrbitTest.exe"));
            File.WriteAllText(Path.Combine(orbit, "app-info.json"), "{\"schema\":1,\"id\":\"orbittest\",\"name\":\"Orbit Test\",\"version\":\"1.0.0\",\"repo\":\"Sezekai/orbit-test\",\"exe\":\"OrbitTest.exe\"}");
            var folders = await local.PostAsync("/apps/found/folders", Json(new PathsRequest(new List<string> { apps }), J.Default.PathsRequest));
            if (!folders.IsSuccessStatusCode) { Fail("adding a folder to look in"); return; }

            async Task<FoundAppDto?> WaitFor(Func<FoundAppDto, bool> match)
            {
                await http.PostAsync("/apps/found/scan", null);
                var until = DateTime.UtcNow.AddSeconds(45);
                while (DateTime.UtcNow < until)
                {
                    await Task.Delay(1000);
                    var f = JsonSerializer.Deserialize(await http.GetStringAsync("/apps/found"), J.Default.FoundDto)!;
                    if (!f.Scanning && f.Items.FirstOrDefault(match) is { } hit) return hit;
                }
                return null;
            }

            var found = await WaitFor(f => f.Name == "Orbit Test" && f.Kind == "new");
            if (found == null) { Fail("a new app in a folder Tether looks in wasn't found"); return; }
            Pass($"found a new app (Orbit Test {found.Version}) by its app-info.json");
            var use = await http.PostAsync("/apps/found/use", Json(new KeyRequest(found.Key), J.Default.KeyRequest));
            var list = JsonSerializer.Deserialize(await http.GetStringAsync("/apps"), J.Default.ListAppDto)!;
            var added = list.FirstOrDefault(a => a.Name == "Orbit Test");
            if (use.IsSuccessStatusCode && added != null && added.ExeFound) Pass("the phone added the found app to the list");
            else { Fail("adding a found app from the phone"); return; }

            // It moves: the old place is gone, Tether finds the new one and offers it.
            Directory.Move(Path.Combine(apps, "Orbit"), Path.Combine(apps, "Orbit Moved"));
            var moved = await WaitFor(f => f.Kind == "moved" && f.AppId == added.Id);
            if (moved == null) Fail("a listed app that moved wasn't found at its new place");
            else
            {
                await http.PostAsync("/apps/found/use", Json(new KeyRequest(moved.Key), J.Default.KeyRequest));
                list = JsonSerializer.Deserialize(await http.GetStringAsync("/apps"), J.Default.ListAppDto)!;
                var after = list.FirstOrDefault(a => a.Id == added.Id);
                if (after != null && after.ExeFound && after.Path.Contains("Orbit Moved")) Pass("a moved app was pointed at its new place, keeping its settings");
                else Fail("pointing a moved app at its new place");
            }
            await http.DeleteAsync($"/apps/{added.Id}");
        }
        catch (Exception ex) { Fail($"finding apps crashed: {ex.Message}"); }
        finally
        {
            await local.PostAsync("/apps/found/folders", Json(new PathsRequest(new List<string>()), J.Default.PathsRequest));
            try { Directory.Delete(tmp, true); } catch { }
        }
    }

    static async Task UpdateTest(HttpClient http, HttpClient local)
    {
        var script = Path.Combine(Paths.AppDir, "apply-update.ps1");
        var ping = Path.Combine(Environment.SystemDirectory, "PING.EXE");
        if (!File.Exists(script) || !File.Exists(ping)) { Warn("skipped the update test (needs the packaged apply-update.ps1 and ping.exe)"); return; }
        var updates = JsonSerializer.Deserialize(await http.GetStringAsync("/updates"), J.Default.ListUpdateDto)!;
        var self = updates.FirstOrDefault(u => u.Id == Updates.SelfId);
        if (self is { Supported: true } && self.Installed == Program.Version) Pass($"Tether can update itself (app-info.json says {self.Installed})");
        else Fail($"Tether's own update entry: {self?.Reason} {self?.Installed}");

        var root = Path.Combine(Path.GetTempPath(), "tether-update-test-" + Guid.NewGuid().ToString("N")[..6]);
        var app = Path.Combine(root, "Fake", "App");
        Directory.CreateDirectory(app);
        var exe = Path.Combine(app, "FakeApp.exe");
        File.Copy(ping, exe);
        static string Info(string v) => $"{{\"schema\":1,\"name\":\"Fake\",\"version\":\"{v}\",\"repo\":\"test/fake\",\"exe\":\"FakeApp.exe\",\"windowsAsset\":\"-windows.zip\"}}";
        File.WriteAllText(Path.Combine(app, "app-info.json"), Info("1.0.0"));

        // The new release.
        var zipPath = Path.Combine(root, "Fake-v1.1.0-windows.zip");
        using (var z = System.IO.Compression.ZipFile.Open(zipPath, System.IO.Compression.ZipArchiveMode.Create))
        {
            void Add(string name, byte[] data) { using var s = z.CreateEntry("Fake/App/" + name).Open(); s.Write(data); }
            Add("app-info.json", Encoding.UTF8.GetBytes(Info("1.1.0")));
            Add("FakeApp.exe", File.ReadAllBytes(ping));
            Add("apply-update.ps1", File.ReadAllBytes(script));
            Add("new.txt", Encoding.UTF8.GetBytes("only in 1.1.0"));
        }
        var zip = File.ReadAllBytes(zipPath);
        var sha = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(zip)).ToLowerInvariant();

        // A stand-in for GitHub.
        var listener = new System.Net.Sockets.TcpListener(System.Net.IPAddress.Loopback, 0);
        listener.Start();
        int port = ((System.Net.IPEndPoint)listener.LocalEndpoint).Port;
        var release = $"{{\"tag_name\":\"v1.1.0\",\"html_url\":\"http://127.0.0.1:{port}/\",\"body\":\"- test\",\"assets\":[{{\"name\":\"Fake-v1.1.0-windows.zip\",\"size\":{zip.Length},\"digest\":\"sha256:{sha}\",\"browser_download_url\":\"http://127.0.0.1:{port}/zip\"}}]}}";
        using var stop = new CancellationTokenSource();
        _ = Task.Run(async () =>
        {
            while (!stop.IsCancellationRequested)
            {
                System.Net.Sockets.TcpClient c;
                try { c = await listener.AcceptTcpClientAsync(stop.Token); } catch { break; }
                _ = Task.Run(async () =>
                {
                    using (c)
                    {
                        var ns = c.GetStream();
                        var buf = new byte[8192]; var head = new StringBuilder();
                        while (!head.ToString().Contains("\r\n\r\n")) { int n = await ns.ReadAsync(buf); if (n == 0) return; head.Append(Encoding.ASCII.GetString(buf, 0, n)); }
                        var path = head.ToString().Split(' ')[1];
                        var body = path.EndsWith("/zip") ? zip : Encoding.UTF8.GetBytes(release);
                        var type = path.EndsWith("/zip") ? "application/octet-stream" : "application/json";
                        await ns.WriteAsync(Encoding.ASCII.GetBytes($"HTTP/1.1 200 OK\r\nContent-Type: {type}\r\nContent-Length: {body.Length}\r\nConnection: close\r\n\r\n"));
                        await ns.WriteAsync(body);
                    }
                });
            }
        });
        Environment.SetEnvironmentVariable("TETHER_GITHUB", $"http://127.0.0.1:{port}");
        Environment.SetEnvironmentVariable("TETHER_TEST_FAST", "1");
        Process? running = null;
        string? id = null;
        try
        {
            var add = await local.PostAsync("/apps", Json(new AppEditDto(null, "Fake", exe, "", "", "process", 0, "never", 0), J.Default.AppEditDto));
            var apps = JsonSerializer.Deserialize(await http.GetStringAsync("/apps"), J.Default.ListAppDto)!;
            id = apps.FirstOrDefault(a => a.Name == "Fake")?.Id;
            if (!add.IsSuccessStatusCode || id == null) { Fail("adding the fake app for the update test"); return; }
            await local.PostAsync("/updates/check", null);
            UpdateDto? U() => JsonSerializer.Deserialize(http.GetStringAsync("/updates").Result, J.Default.ListUpdateDto)!.FirstOrDefault(u => u.Id == id);
            var u = U();
            if (u is { Supported: true, Available: true, Latest: "1.1.0", Installed: "1.0.0" }) Pass($"the phone sees an update for the fake app: {u.Installed} → {u.Latest} ({u.Size} bytes)");
            else { Fail($"update not seen: {u?.Reason} {u?.CheckError} {u?.Installed}->{u?.Latest}"); return; }

            async Task<(UpdateDto? Last, string Seen)> Follow()
            {
                var seen = new List<string>(); UpdateDto? last = null;
                for (int i = 0; i < 240; i++)
                {
                    await Task.Delay(500);
                    last = U();
                    var tag = last?.Phase + (last?.Phase == "downloading" ? $" {last.Received}/{last.Total}" : "");
                    if (seen.Count == 0 || seen[^1] != tag) seen.Add(tag ?? "");
                    if (last?.Phase is "done" or "failed" or "idle") break;
                }
                return (last, string.Join(" · ", seen));
            }

            // 1. It's open and can't be asked to close: nothing may change.
            running = Process.Start(new ProcessStartInfo(exe, "-n 300 127.0.0.1") { UseShellExecute = false, CreateNoWindow = true });
            await Task.Delay(1000);
            await http.PostAsync($"/updates/{id}/start", Json(new UpdateRequest(false, null), J.Default.UpdateRequest));
            var (r1, seen1) = await Follow();
            bool unchanged = File.ReadAllText(Path.Combine(app, "app-info.json")).Contains("1.0.0") && !File.Exists(Path.Combine(app, "new.txt"));
            if (r1?.Phase == "failed" && unchanged && !running.HasExited) Pass($"an app that won't close isn't touched: \"{r1.Message}\" ({seen1})");
            else Fail($"update of a running app: {r1?.Phase} \"{r1?.Message}\", unchanged {unchanged} ({seen1})");

            // 2. Force update: it's ended, updated, and not reopened.
            await http.PostAsync($"/updates/{id}/start", Json(new UpdateRequest(true, false), J.Default.UpdateRequest));
            var (r2, seen2) = await Follow();
            bool updated = File.ReadAllText(Path.Combine(app, "app-info.json")).Contains("1.1.0") && File.Exists(Path.Combine(app, "new.txt"));
            if (r2?.Phase == "done" && updated && running.HasExited) Pass($"Force update put 1.1.0 in place: \"{r2.Message}\" ({seen2})");
            else Fail($"forced update: {r2?.Phase} \"{r2?.Message}\", updated {updated}, ended {running.HasExited} ({seen2})");
            if (!Directory.Exists(Path.Combine(root, "Fake", "App.old"))) Pass("the old version was tidied away"); else Warn("App.old was left behind");
            var after = U();
            if (after is { Installed: "1.1.0", Available: false }) Pass("the fake app now reports 1.1.0, up to date"); else Fail($"after the update it says {after?.Installed}");
        }
        finally
        {
            try { if (running is { HasExited: false }) running.Kill(); } catch { }
            stop.Cancel();
            listener.Stop();
            Environment.SetEnvironmentVariable("TETHER_GITHUB", null);
            Environment.SetEnvironmentVariable("TETHER_TEST_FAST", null);
            if (id != null) await http.DeleteAsync($"/apps/{id}");
            var log = Path.Combine(root, "Fake", ".update-tether", "update.log");
            if (File.Exists(log)) Report.AppendLine("      update.log: " + File.ReadAllText(log).Replace("\n", "\n      "));
            try { Directory.Delete(root, true); } catch { }
        }
    }

    static StringContent Json<T>(T value, System.Text.Json.Serialization.Metadata.JsonTypeInfo<T> info) =>
        new(JsonSerializer.Serialize(value, info), Encoding.UTF8, "application/json");
}
