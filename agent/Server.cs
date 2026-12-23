using System.Net;
using System.Text.Json;
using System.Text.Json.Serialization.Metadata;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Logging;

namespace Tether.Agent;

/// <summary>
/// The helper's little web server on the home network. Every call needs the token a phone got
/// when it was paired (or the local token, for the Tether window on this PC), except /hello and /pair.
/// </summary>
public static class Server
        {
    static WebApplication? _app;

    public static HelloDto Hello() => new("tether", Config.Settings.PcId, Config.Settings.PcName, Program.Version, Config.Settings.Port, Config.CanPair);

    public static async Task Json<T>(HttpContext ctx, T value, JsonTypeInfo<T> info)
    {
        ctx.Response.ContentType = "application/json; charset=utf-8";
        ctx.Response.Headers.CacheControl = "no-store";
        await JsonSerializer.SerializeAsync(ctx.Response.Body, value, info, ctx.RequestAborted);
    }

    static Task Ok(HttpContext ctx, (bool Ok, string Message) r)
    {
        if (!r.Ok) ctx.Response.StatusCode = 400;
        return Json(ctx, new OkDto(r.Ok, r.Message), J.Default.OkDto);
    }

    static Task Fail(HttpContext ctx, int status, string message)
    {
        ctx.Response.StatusCode = status;
        return Json(ctx, new ErrorDto(message), J.Default.ErrorDto);
    }

    static async Task<T?> Body<T>(HttpContext ctx, JsonTypeInfo<T> info)
    {
        try { return await JsonSerializer.DeserializeAsync(ctx.Request.Body, info, ctx.RequestAborted); }
        catch { return default; }
    }

    public static bool IsLoopback(HttpContext ctx) => ctx.Connection.RemoteIpAddress is IPAddress ip && IPAddress.IsLoopback(ip.IsIPv4MappedToIPv6 ? ip.MapToIPv4() : ip);

    static string TokenOf(HttpContext ctx)
    {
        var auth = ctx.Request.Headers.Authorization.ToString();
        if (auth.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase)) return auth[7..].Trim();
        return ctx.Request.Query["t"].ToString();
    }

    /// <summary>Who is calling: the local window, a paired phone, or nobody we know.</summary>
    static (bool Allowed, bool Local, Device? Device) Who(HttpContext ctx)
    {
        var token = TokenOf(ctx);
        if (token.Length == 0) return (false, false, null);
        if (token == Config.LocalToken && IsLoopback(ctx)) return (true, true, null);
        var dev = Config.FindDevice(token);
        if (dev == null) return (false, false, null);
        var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        var ip = ctx.Connection.RemoteIpAddress?.MapToIPv4().ToString() ?? "";
        bool save = now - dev.LastSeen > 60000 || dev.LastIp != ip;
        dev.LastSeen = now;
        dev.LastIp = ip;
        if (save) Config.SaveDevices();
        Awake.PhoneSeen();
        return (true, false, dev);
    }

    public static void Start(int port)
    {
        var builder = WebApplication.CreateSlimBuilder(new WebApplicationOptions { ContentRootPath = Paths.AppDir });
        builder.Logging.ClearProviders();
        builder.WebHost.ConfigureKestrel(o =>
        {
            o.ListenAnyIP(port);
            o.Limits.MaxRequestBodySize = null; // files from the phone can be any size
            o.Limits.MinRequestBodyDataRate = null;
            o.AddServerHeader = false;
        });
        var app = builder.Build();

        // Who's allowed in. Local-only routes need the local token from this PC.
        app.Use(async (ctx, next) =>
        {
            var path = ctx.Request.Path.Value ?? "";
            if (path is "/hello" or "/pair") { await next(); return; }
            var (allowed, local, device) = Who(ctx);
            if (!allowed) { await Fail(ctx, 401, "This phone isn't paired with the PC any more. Pair it again from Settings."); return; }
            if (path.StartsWith("/local/") && !local) { await Fail(ctx, 403, "That can only be done in the Tether window on the PC."); return; }
            ctx.Items["local"] = local;
            ctx.Items["device"] = device;
            try { await next(); }
            catch (OperationCanceledException) { }
            catch (Exception ex)
            {
                Log.Crash(ex, $"answering {ctx.Request.Method} {path}");
                if (!ctx.Response.HasStarted) await Fail(ctx, 500, $"Something went wrong on the PC: {ex.Message}");
            }
        });

        static bool Local(HttpContext c) => c.Items["local"] is true;
        static string Rv(HttpContext c, string key) => c.Request.RouteValues[key]?.ToString() ?? "";
        void Get(string path, RequestDelegate d) => app.MapGet(path, d);
        void Post(string path, RequestDelegate d) => app.MapPost(path, d);
        void Del(string path, RequestDelegate d) => app.MapDelete(path, d);

        // ---------- Hello and pairing ----------
        Get("/hello", (HttpContext c) => Json(c, Hello(), J.Default.HelloDto));
        Post("/pair", async (HttpContext c) =>
        {
            var req = await Body(c, J.Default.PairRequest);
            if (req == null) { await Fail(c, 400, "Pairing needs a code."); return; }
            var ip = c.Connection.RemoteIpAddress?.MapToIPv4().ToString() ?? "";
            var (dev, token, error) = Config.Pair(req.Code, req.Device, ip);
            if (dev == null) { await Fail(c, 403, error); return; }
            await Json(c, new PairResult(token, dev.Id, Config.Settings.PcId, Config.Settings.PcName, Discovery.Macs(), Config.Settings.Port, Program.Version), J.Default.PairResult);
        });
        Post("/local/pair-code", (HttpContext c) => Json(c, Config.NewPairCode(), J.Default.PairCodeDto));
        Get("/local/screen", (HttpContext c) =>
        {
            var s = WindowLauncher.PendingScreen ?? "";
            WindowLauncher.PendingScreen = null;
            return Json(c, new OkDto(true, s), J.Default.OkDto);
        });
        Del("/devices/{id}", (HttpContext c) =>
        {
            var id = Rv(c, "id");
            var me = c.Items["device"] as Device;
            if (!Local(c) && (me == null || (id != "me" && id != me.Id))) return Fail(c, 403, "A phone can only forget itself. Remove other phones in the Tether window on the PC.");
            var target = id == "me" ? me : Config.Devices.FirstOrDefault(d => d.Id == id);
            if (target == null) return Ok(c, (false, "That phone isn't paired."));
            Config.Devices.Remove(target);
            Config.SaveDevices();
            Log.Info($"Forgot the phone \"{target.Name}\".");
            return Ok(c, (true, $"Forgot {target.Name}. It will need pairing again."));
        });

        // ---------- About this PC, settings ----------
        Get("/info", (HttpContext c) =>
        {
            var devices = Config.Devices.Select(d => new DeviceDto(d.Id, d.Name, d.PairedAt, d.LastSeen, d.LastIp,
                DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() - d.LastSeen < 90000)).ToList();
            var info = new InfoDto(Config.Settings.PcId, Config.Settings.PcName, Program.Version, Discovery.Macs(), Environment.UserName,
                Environment.TickCount64, Awake.WokeRemotely, Awake.KeepingAwake, Awake.Reason, Awake.SleepAgainInSeconds,
                devices, Config.Settings, Paths.Root, Paths.Data, Local(c));
            return Json(c, info, J.Default.InfoDto);
        });
        Post("/settings", async (HttpContext c) =>
        {
            var p = await Body(c, J.Default.SettingsPatch);
            if (p == null) { await Fail(c, 400, "No settings were sent."); return; }
            var s = Config.Settings;
            if (p.SleepAgainEnabled is bool sae) s.SleepAgainEnabled = sae;
            if (p.SleepAgainMinutes is int sam) s.SleepAgainMinutes = Math.Clamp(sam, 1, 240);
            if (Local(c))
            {
                if (!string.IsNullOrWhiteSpace(p.PcName)) s.PcName = p.PcName.Trim();
                if (p.VisibleFolders != null) s.VisibleFolders = p.VisibleFolders.Where(Directory.Exists).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
                if (p.HiddenFolders != null) s.HiddenFolders = p.HiddenFolders.Distinct(StringComparer.OrdinalIgnoreCase).ToList();
                if (p.StartWithWindows is bool sw && sw != s.StartWithWindows) Startup.Set(sw);
            }
            else if (p.PcName != null || p.VisibleFolders != null || p.HiddenFolders != null || p.StartWithWindows != null)
            {
                await Fail(c, 403, "Those settings can only be changed in the Tether window on the PC.");
                return;
            }
            Config.SaveSettings();
            await Ok(c, (true, "Saved."));
        });
        Get("/log", (HttpContext c) =>
        {
            long.TryParse(c.Request.Query["since"], out var since);
            return Json(c, Log.Since(since), J.Default.ListLogLine);
        });

        // ---------- Apps ----------
        Get("/apps", (HttpContext c) => { Apps.Poke(); return Json(c, Apps.List(), J.Default.ListAppDto); });
        Post("/apps/{id}/open", (HttpContext c) => { var id = Rv(c, "id"); return Ok(c, Apps.Open(id)); });
        Post("/apps/{id}/close", async (HttpContext c) =>
        {
            var id = Rv(c, "id");
            var req = await Body(c, J.Default.CloseRequest);
            await Ok(c, Apps.Close(id, req?.Force ?? false));
        });
        Get("/apps/{id}/icon", async (HttpContext c) =>
        {
            var id = Rv(c, "id");
            var png = await Apps.Icon(id);
            if (png == null) { c.Response.StatusCode = 404; return; }
            c.Response.ContentType = "image/png";
            c.Response.Headers.CacheControl = "max-age=3600";
            await c.Response.Body.WriteAsync(png);
        });
        Post("/apps", async (HttpContext c) =>
        {
            var d = await Body(c, J.Default.AppEditDto);
            if (d == null) { await Fail(c, 400, "No app was sent."); return; }
            var (ok, msg, _) = await Apps.Save(d, Local(c));
            await Ok(c, (ok, msg));
        });
        Del("/apps/{id}", (HttpContext c) => { var id = Rv(c, "id"); return Ok(c, Apps.Remove(id)); });
        Post("/apps/order", async (HttpContext c) =>
        {
            var d = await Body(c, J.Default.PathsRequest);
            if (d != null) Apps.Reorder(d.Paths);
            await Ok(c, (true, "Saved."));
        });
        Get("/startmenu", async (HttpContext c) => await Json(c, await StartMenu.List(), J.Default.ListStartMenuItem));

        // ---------- Apps found on the PC (new ones, and new places for moved ones) ----------
        Get("/apps/found", (HttpContext c) => Json(c, Discover.Get(), J.Default.FoundDto));
        Post("/apps/found/scan", (HttpContext c) => { StartMenu.Forget(); Discover.Poke(); return Ok(c, (true, "Looking for your apps…")); });
        Post("/apps/found/use", async (HttpContext c) =>
        {
            var d = await Body(c, J.Default.KeyRequest);
            if (d == null) { await Fail(c, 400, "Nothing was chosen."); return; }
            await Ok(c, await Discover.Use(d.Key));
        });
        Post("/apps/found/dismiss", async (HttpContext c) =>
        {
            var d = await Body(c, J.Default.KeyRequest);
            if (d != null) Discover.Dismiss(d.Key);
            await Ok(c, (true, "Hidden. It won't be suggested again."));
        });
        Post("/apps/found/folders", async (HttpContext c) =>
        {
            var d = await Body(c, J.Default.PathsRequest);
            if (d == null) { await Fail(c, 400, "No folders were sent."); return; }
            var bad = d.Paths.FirstOrDefault(p => !Directory.Exists(p));
            if (bad != null) { await Fail(c, 400, $"{bad} wasn't found."); return; }
            Discover.SetFolders(d.Paths);
            await Ok(c, (true, "Saved. Looking there now…"));
        });

        // ---------- Updates (the apps in the list, and Tether itself as "tether") ----------
        Get("/updates", (HttpContext c) => Json(c, Updates.List(), J.Default.ListUpdateDto));
        Post("/updates/check", async (HttpContext c) => await Ok(c, await Updates.CheckNow()));
        Post("/updates/{id}/start", async (HttpContext c) =>
        {
            var id = Rv(c, "id");
            var req = await Body(c, J.Default.UpdateRequest);
            await Ok(c, Updates.Start(id, req?.Force ?? false, req?.Reopen, fromPhone: !Local(c)));
        });
        Post("/updates/{id}/cancel", (HttpContext c) => Ok(c, Updates.Cancel(Rv(c, "id"))));

        // ---------- System and processes ----------
        Get("/system", (HttpContext c) => Json(c, Monitor.Get(), J.Default.SystemDto));
        Get("/processes", (HttpContext c) =>
        {
            var appByExe = Config.Apps.Where(a => a.Exe.Length > 0).GroupBy(a => a.Exe, StringComparer.OrdinalIgnoreCase).ToDictionary(g => g.Key, g => g.First().Id, StringComparer.OrdinalIgnoreCase);
            var list = Procs.Snapshot().Where(p => p.Pid > 0).Select(p => new ProcDto(p.Pid, p.Name, Math.Round(Procs.CpuPercent(p.Pid), 1),
                Math.Round(p.WorkingSet / 1048576.0, 1), p.Path != null && appByExe.TryGetValue(p.Path, out var aid) ? aid : "",
                Procs.IsProtected(p), p.Path ?? "")).ToList();
            return Json(c, list, J.Default.ListProcDto);
        });
        Post("/processes/{pid}/end", async (HttpContext c) =>
        {
            int.TryParse(Rv(c, "pid"), out var pid);
            var req = await Body(c, J.Default.EndRequest);
            var info = Procs.Snapshot().FirstOrDefault(p => p.Pid == pid);
            if (info == null) { await Ok(c, (false, "That program has already closed.")); return; }
            if (Procs.IsProtected(info)) { await Ok(c, (false, $"{info.Name} is part of Windows (or Tether), so it can't be ended from the phone.")); return; }
            try
            {
                if (!(req?.Force ?? false) && Windows.AskToClose(new[] { pid }) > 0) { Log.Info($"Asked {info.Name} to close."); await Ok(c, (true, $"Asked {info.Name} to close.")); return; }
                using var p = System.Diagnostics.Process.GetProcessById(pid);
                p.Kill();
                Log.Info($"Ended {info.Name} ({pid}) from the phone.");
                await Ok(c, (true, $"Ended {info.Name}."));
            }
            catch (Exception ex) { await Ok(c, (false, $"{info.Name} couldn't be ended: {ex.Message}")); }
        });
        Post("/power/{action}", (HttpContext c) => { var action = Rv(c, "action"); return Ok(c, Power.Do(action)); });

        // ---------- Files ----------
        Get("/files/roots", (HttpContext c) => Json(c, Files.Roots(), J.Default.RootsDto));
        Get("/files/list", async (HttpContext c) =>
        {
            var (folder, error) = Files.List(c.Request.Query["path"]);
            if (folder == null) { await Fail(c, 404, error); return; }
            await Json(c, folder, J.Default.FolderDto);
        });
        Get("/files/thumb", async (HttpContext c) =>
        {
            var path = Files.Allowed(c.Request.Query["path"]);
            if (path == null) { c.Response.StatusCode = 404; return; }
            int.TryParse(c.Request.Query["size"], out var size);
            var png = await Shell.Thumbnail(path, size <= 0 ? 160 : size, iconOnly: c.Request.Query["icon"] == "1");
            if (png == null) { c.Response.StatusCode = 404; return; }
            c.Response.ContentType = "image/png";
            c.Response.Headers.CacheControl = "max-age=600";
            await c.Response.Body.WriteAsync(png, c.RequestAborted);
        });
        app.MapMethods("/files/raw", new[] { "GET", "HEAD" }, (RequestDelegate)(c => Files.Send(c, c.Request.Query["path"], c.Request.Query["dl"] == "1")));
        Post("/files/upload", async (HttpContext c) =>
        {
            var (ok, msg, entry) = await Files.Receive(c, c.Request.Query["dir"], c.Request.Query["name"]);
            if (!ok) { await Ok(c, (false, msg)); return; }
            await Json(c, entry!, J.Default.FileEntry);
        });
        Post("/files/open", async (HttpContext c) => await Ok(c, Files.OpenOnPc((await Body(c, J.Default.PathRequest))?.Path)));
        Post("/files/reveal", async (HttpContext c) => await Ok(c, Files.ShowInExplorer((await Body(c, J.Default.PathRequest))?.Path)));
        Post("/files/rename", async (HttpContext c) =>
        {
            var r = await Body(c, J.Default.RenameRequest);
            await Ok(c, r == null ? (false, "Nothing to rename.") : Files.Rename(r.Path, r.NewName));
        });
        Post("/files/move", async (HttpContext c) =>
        {
            var r = await Body(c, J.Default.MoveRequest);
            await Ok(c, r == null ? (false, "Nothing to move.") : Files.Move(r.Paths, r.Dest));
        });
        Post("/files/mkdir", async (HttpContext c) =>
        {
            var r = await Body(c, J.Default.MkdirRequest);
            await Ok(c, r == null ? (false, "No folder name.") : Files.Mkdir(r.Dir, r.Name));
        });
        Post("/files/recycle", async (HttpContext c) =>
        {
            var r = await Body(c, J.Default.PathsRequest);
            await Ok(c, r == null || r.Paths.Count == 0 ? (false, "Nothing was chosen.") : await Files.Recycle(r.Paths));
        });
        Get("/files/search", (HttpContext c) => Files.Search(c, c.Request.Query["root"], c.Request.Query["q"]));
        Get("/files/movelog", (HttpContext c) => Json(c, MoveLog.List(), J.Default.ListMoveLogEntry));
        Post("/files/undo", async (HttpContext c) => await Ok(c, MoveLog.Undo((await Body(c, J.Default.UndoRequest))?.Id)));

        // ---------- Clipboard and links ----------
        Get("/clipboard", async (HttpContext c) => await Json(c, await Clip.Peek(), J.Default.ClipboardDto));
        Get("/clipboard/image", async (HttpContext c) =>
        {
            var png = await Clip.Image();
            if (png == null) { c.Response.StatusCode = 404; return; }
            c.Response.ContentType = "image/png";
            await c.Response.Body.WriteAsync(png, c.RequestAborted);
        });
        Post("/clipboard/text", async (HttpContext c) =>
        {
            var r = await Body(c, J.Default.TextRequest);
            bool ok = r != null && await Clip.SetText(r.Text);
            await Ok(c, (ok, ok ? "Copied to the PC's clipboard." : "The PC's clipboard is busy. Try again."));
        });
        Post("/clipboard/image", async (HttpContext c) =>
        {
            int.TryParse(c.Request.Query["w"], out var w);
            int.TryParse(c.Request.Query["h"], out var h);
            if (w <= 0 || h <= 0 || (long)w * h > 60_000_000) { await Ok(c, (false, "That picture's size wasn't sent.")); return; }
            var buf = new byte[w * h * 4];
            int read = 0;
            while (read < buf.Length)
            {
                int n = await c.Request.Body.ReadAsync(buf.AsMemory(read), c.RequestAborted);
                if (n <= 0) break;
                read += n;
            }
            bool ok = read == buf.Length && await Clip.SetImage(buf, w, h);
            await Ok(c, (ok, ok ? "Picture copied to the PC's clipboard." : "The picture couldn't be put on the clipboard."));
        });
        Post("/open-url", async (HttpContext c) =>
        {
            var r = await Body(c, J.Default.UrlRequest);
            if (r == null || !Uri.TryCreate(r.Url.Trim(), UriKind.Absolute, out var uri) || (uri.Scheme != "http" && uri.Scheme != "https"))
            { await Ok(c, (false, "Only web links (http or https) can be opened.")); return; }
            try
            {
                System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(uri.AbsoluteUri) { UseShellExecute = true })?.Dispose();
                Log.Info($"Opened {uri.Host} in the PC's browser.");
                await Ok(c, (true, "Opened on the PC."));
            }
            catch (Exception ex) { await Ok(c, (false, ex.Message)); }
        });

        // ---------- Storage, reset, firewall, quit (local window only) ----------
        Get("/local/storage", (HttpContext c) =>
        {
            var items = new List<StorageItem>
            {
                new("Settings, paired phones, app list and move log", Paths.Data, Paths.FolderSize(Paths.Data) - Paths.FolderSize(Paths.Logs), true, false),
                new("Logs", Paths.Logs, Paths.FolderSize(Paths.Logs), false, true),
                new("The program", Paths.AppDir, Paths.FolderSize(Paths.AppDir), false, false),
            };
            return Json(c, items, J.Default.ListStorageItem);
        });
        Post("/local/storage/move", async (HttpContext c) =>
        {
            var r = await Body(c, J.Default.MoveStorageRequest);
            await Ok(c, r == null ? (false, "No folder was chosen.") : Storage.MoveData(r.To));
        });
        Post("/local/storage/clear-logs", (HttpContext c) => Ok(c, Storage.ClearLogs()));
        Post("/local/reset/{part}", (HttpContext c) => { var part = Rv(c, "part"); return Ok(c, Storage.Reset(part)); });
        Post("/local/firewall", (HttpContext c) => Ok(c, Storage.AllowThroughFirewall()));
        Post("/local/show", (HttpContext c) => { WindowLauncher.Open(); return Ok(c, (true, "Shown.")); });
        Post("/local/quit", (HttpContext c) => { Task.Run(async () => { await Task.Delay(300); Program.Quit(); }); return Ok(c, (true, "Tether is closing.")); });

        _app = app;
        app.StartAsync().GetAwaiter().GetResult();
        Log.Info($"Listening for your phone on port {port}.");
    }

    public static void Stop()
    {
        try { _app?.StopAsync().Wait(2000); } catch { }
    }
}
