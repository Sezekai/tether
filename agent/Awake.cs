using System.Diagnostics;

namespace Tether.Agent;

/// <summary>
/// Keeps the PC awake while something needs it (the phone is using Tether, a file is copying,
/// an app is opening or in use), and after a wake from the phone, puts it back to sleep once
/// nothing has needed it for a while ("Sleep again when done").
/// </summary>
public static class Awake
{
    static Thread? _thread;
    static long _phoneSeenAt = -1_000_000;
    static long? _wokeAt;
    static uint _inputAtWake;
    static long? _idleSince;
    static bool _holding;
    static string _reason = "";
    public static int ActiveTransfers;
    public static int ActiveSearches;

    static long Now => Environment.TickCount64;

    public static bool PhoneActive => Now - Interlocked.Read(ref _phoneSeenAt) < 90_000;
    public static bool KeepingAwake => _holding;
    public static string Reason => _reason;
    public static bool WokeRemotely => _wokeAt != null;

    public static int SleepAgainInSeconds
    {
        get
        {
            if (_wokeAt == null || !Config.Settings.SleepAgainEnabled || _idleSince is not long idle) return -1;
            return (int)Math.Max(0, (Config.Settings.SleepAgainMinutes * 60000L - (Now - idle)) / 1000);
        }
    }

    public static void PhoneSeen() => Interlocked.Exchange(ref _phoneSeenAt, Now);

    public static void Start()
    {
        Tray.Resumed += () =>
        {
            _wokeAt = Now;
            _inputAtWake = Native.LastInputTick();
            _idleSince = null;
            Log.Info("The PC woke up.");
        };
        Tray.ResumedByUser += () =>
        {
            if (_wokeAt != null) Log.Info("Someone is using the PC, so it won't go back to sleep by itself.");
            _wokeAt = null;
        };
        Tray.Suspending += () => Log.Info("The PC is going to sleep.");
        // Execution state belongs to a thread, so this one thread owns it for the whole run.
        _thread = new Thread(Loop) { IsBackground = true, Name = "awake" };
        _thread.Start();
    }

    static void Loop()
    {
        while (true)
        {
            try { Tick(); } catch (Exception ex) { Log.Warn($"Keep-awake check failed: {ex.Message}"); }
            Thread.Sleep(5000);
        }
    }

    static void Tick()
    {
        string reason =
            ActiveTransfers > 0 ? "copying files" :
            ActiveSearches > 0 ? "searching files" :
            PhoneActive ? "your phone is using Tether" :
            Apps.AwakeReason();
        _reason = reason;
        bool hold = reason.Length > 0;
        if (hold != _holding)
        {
            Native.SetThreadExecutionState(hold ? Native.ES_CONTINUOUS | Native.ES_SYSTEM_REQUIRED : Native.ES_CONTINUOUS);
            _holding = hold;
            Log.Info(hold ? $"Keeping the PC awake: {reason}." : "Nothing needs the PC now, so it can sleep normally.");
        }
        else if (hold) Native.SetThreadExecutionState(Native.ES_CONTINUOUS | Native.ES_SYSTEM_REQUIRED);

        // Someone at the keyboard? Then it's not an unattended wake any more.
        if (_wokeAt != null && Native.LastInputTick() != _inputAtWake)
        {
            Log.Info("Someone is using the PC, so it won't go back to sleep by itself.");
            _wokeAt = null;
        }

        Tray.SetStatus(
            Awake.KeepingAwake ? $"Tether: keeping the PC awake ({reason})" :
            Config.Devices.Count == 0 ? "Tether: no phone paired yet" : "Tether: ready for your phone");

        if (_wokeAt == null || !Config.Settings.SleepAgainEnabled) { _idleSince = null; return; }
        if (hold) { _idleSince = null; return; }
        _idleSince ??= Now;
        if (Now - _idleSince.Value >= Config.Settings.SleepAgainMinutes * 60000L)
        {
            Log.Info($"Woken from the phone and unused for {Config.Settings.SleepAgainMinutes} min, so going back to sleep.");
            _wokeAt = null;
            _idleSince = null;
            Power.Sleep();
        }
    }
}

/// <summary>Lock, sleep, screen off, restart and shut down.</summary>
public static class Power
{
    public static (bool Ok, string Message) Do(string action)
    {
        switch (action)
        {
            case "lock":
                return Native.LockWorkStation() ? (true, "Locked.") : (false, "Windows wouldn't lock (no one may be logged in).");
            case "sleep":
                Later(() => Sleep());
                return (true, "Going to sleep. Wake it again from the Home screen.");
            case "screenoff":
                Later(() => Native.PostMessageW(Tray.Handle, Native.WM_SYSCOMMAND, (IntPtr)Native.SC_MONITORPOWER, (IntPtr)2));
                return (true, "Screen off.");
            case "restart":
                return Run("/r /t 5 /c \"Restarting from Tether\"", "Restarting in 5 seconds.");
            case "shutdown":
                return Run("/s /t 5 /c \"Shutting down from Tether\"", "Shutting down in 5 seconds.");
            default:
                return (false, "Tether doesn't know that action.");
        }
    }

    public static void Sleep()
    {
        Log.Info("Putting the PC to sleep.");
        if (!Native.SetSuspendState(false, false, false)) Log.Warn("Windows didn't go to sleep (sleep may be turned off).");
    }

    static void Later(Action a) => Task.Run(async () => { await Task.Delay(1200); a(); });

    static (bool, string) Run(string args, string message)
    {
        try
        {
            Process.Start(new ProcessStartInfo("shutdown.exe", args) { CreateNoWindow = true, UseShellExecute = false })?.Dispose();
            Log.Info(message);
            return (true, message);
        }
        catch (Exception ex) { return (false, $"Windows refused: {ex.Message}"); }
    }
}
