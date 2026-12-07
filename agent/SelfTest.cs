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

        var forget = await http.DeleteAsync("/devices/me");
        var after = await http.GetAsync("/info");
        if (forget.IsSuccessStatusCode && (int)after.StatusCode == 401) Pass("a phone can forget itself, and its token stops working"); else Fail("forget phone");

        var log = await local.GetStringAsync("/log?since=0");
        if (log.Length > 50) Pass("the log is readable"); else Fail("log");
        try { Directory.Delete(play, true); } catch { }
    }

    static StringContent Json<T>(T value, System.Text.Json.Serialization.Metadata.JsonTypeInfo<T> info) =>
        new(JsonSerializer.Serialize(value, info), Encoding.UTF8, "application/json");
}
