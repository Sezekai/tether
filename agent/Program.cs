using System.Diagnostics;
using System.Net.Http;
using System.Reflection;

namespace Tether.Agent;

public static class Program
{
    public static string Version { get; } =
        Assembly.GetExecutingAssembly().GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion.Split('+')[0]
        ?? Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "1.0.0";

    static readonly ManualResetEventSlim QuitSignal = new();
    static Mutex? _single;

    [STAThread]
    public static int Main(string[] args)
    {
        Paths.Init();
        Log.Init();
        AppDomain.CurrentDomain.UnhandledException += (_, e) => Log.Crash((Exception)e.ExceptionObject, "running");
        TaskScheduler.UnobservedTaskException += (_, e) => { Log.Crash(e.Exception, "running a background task"); e.SetObserved(); };

        if (args.Contains("--selftest") || Environment.GetEnvironmentVariable("TETHER_SELFTEST") == "1")
            return SelfTest.Run();

        // One copy only: opening Tether again shows the window of the copy that's running.
        _single = new Mutex(true, @"Local\TetherAgent-" + Config.Hash(Paths.Data.ToLowerInvariant())[..12], out bool first);
        if (!first)
        {
            TellRunningCopyToShowWindow();
            return 0;
        }

        Log.Info($"Tether {Version} starting. Program: {Paths.AppDir}. Data: {Paths.Data}.");
        Config.Load();
        Config.FindAppsOnFirstRun();
        Updates.TidyOnStart();
        Config.WriteLocalFile(Config.Settings.Port);

        Tray.Start();
        try { Server.Start(Config.Settings.Port); }
        catch (Exception ex)
        {
            Log.Crash(ex, $"starting the server on port {Config.Settings.Port}");
            Log.Error($"Port {Config.Settings.Port} is in use by another program, so the phone can't connect. Close that program, or change TETHER_PORT.");
        }
        Discovery.Start();
        Apps.Start();
        Discover.Start();
        Awake.Start();
        Monitor.Start();
        Startup.Sync();

        // Started by hand (not at login): show the window so it's clear Tether is running.
        if (!args.Contains("--startup")) WindowLauncher.Open(Config.Devices.Count == 0 ? "pair" : null);

        QuitSignal.Wait();
        Log.Info("Tether is closing.");
        Native.SetThreadExecutionState(Native.ES_CONTINUOUS);
        Tray.Remove();
        Discovery.Stop();
        Server.Stop();
        try { File.Delete(Config.LocalFile); } catch { }
        return 0;
    }

    public static void Quit() => QuitSignal.Set();

    public static void Restart()
    {
        Task.Run(async () =>
        {
            await Task.Delay(500);
            try { _single?.ReleaseMutex(); } catch { }
            Process.Start(new ProcessStartInfo(Environment.ProcessPath!, "--startup") { UseShellExecute = false })?.Dispose();
            Quit();
        });
    }

    static void TellRunningCopyToShowWindow()
    {
        try
        {
            // The running copy shows its window when the tray icon is clicked; ask it over the local server.
            var text = File.ReadAllText(Path.Combine(Paths.Data, "local.json"));
            var port = System.Text.RegularExpressions.Regex.Match(text, "\"port\":(\\d+)").Groups[1].Value;
            var token = System.Text.RegularExpressions.Regex.Match(text, "\"token\":\"([^\"]+)\"").Groups[1].Value;
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(3) };
            var req = new HttpRequestMessage(HttpMethod.Post, $"http://127.0.0.1:{port}/local/show");
            req.Headers.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", token);
            http.Send(req);
        }
        catch { }
    }
}
