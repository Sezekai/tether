using System.Collections.Concurrent;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;

namespace Tether.Agent;

/// <summary>
/// The tray icon and a hidden window. The window also hears Windows' sleep and wake
/// messages, and runs clipboard work (which must happen on a thread with a window).
/// </summary>
public static unsafe class Tray
{
    const uint WM_TRAY = Native.WM_APP + 1, WM_RUN = Native.WM_APP + 2;
    const int ID_OPEN = 1, ID_PAIR = 2, ID_STARTUP = 3, ID_QUIT = 4, ID_LOG = 5;

    static IntPtr _hwnd, _icon;
    static uint _taskbarCreated;
    static readonly ConcurrentQueue<Action> Jobs = new();
    static Thread? _thread;
    static readonly ManualResetEventSlim Ready = new();

    public static event Action? Resumed;          // woke up (with or without someone at the PC)
    public static event Action? ResumedByUser;   // someone pressed a key or moved the mouse
    public static event Action? Suspending;
    public static IntPtr Handle => _hwnd;

    public static void Start()
    {
        _thread = new Thread(Loop) { IsBackground = true, Name = "tray" };
        _thread.SetApartmentState(ApartmentState.STA);
        _thread.Start();
        Ready.Wait(5000);
    }

    /// <summary>Runs work on the tray's thread and waits for it.</summary>
    public static Task<T> Invoke<T>(Func<T> work)
    {
        var tcs = new TaskCompletionSource<T>(TaskCreationOptions.RunContinuationsAsynchronously);
        Jobs.Enqueue(() => { try { tcs.SetResult(work()); } catch (Exception ex) { tcs.SetException(ex); } });
        if (_hwnd == IntPtr.Zero || !Native.PostMessageW(_hwnd, WM_RUN, IntPtr.Zero, IntPtr.Zero))
        {
            // No window (should not happen): run here instead.
            while (Jobs.TryDequeue(out var j)) j();
        }
        return tcs.Task;
    }

    static void Loop()
    {
        try
        {
            var hInst = Native.GetModuleHandleW(null);
            fixed (char* cls = "TetherAgentWindow")
            {
                var wc = new Native.WNDCLASSEXW
                {
                    cbSize = (uint)sizeof(Native.WNDCLASSEXW),
                    lpfnWndProc = (IntPtr)(delegate* unmanaged<IntPtr, uint, IntPtr, IntPtr, IntPtr>)&WndProc,
                    hInstance = hInst,
                    lpszClassName = (IntPtr)cls,
                };
                Native.RegisterClassExW(ref wc);
                // A hidden top-level window (not message-only), so it hears power broadcasts.
                _hwnd = Native.CreateWindowExW(0, "TetherAgentWindow", "Tether", 0, 0, 0, 0, 0, IntPtr.Zero, IntPtr.Zero, hInst, IntPtr.Zero);
            }
            _taskbarCreated = Native.RegisterWindowMessageW("TaskbarCreated");
            LoadIcon();
            AddIcon();
        }
        catch (Exception ex) { Log.Crash(ex, "starting the tray icon"); }
        finally { Ready.Set(); }

        while (Native.GetMessageW(out var msg, IntPtr.Zero, 0, 0) > 0)
        {
            Native.TranslateMessage(ref msg);
            Native.DispatchMessageW(ref msg);
        }
    }

    static void LoadIcon()
    {
        var exe = Environment.ProcessPath ?? "";
        IntPtr small;
        if (Native.ExtractIconExW(exe, 0, null, &small, 1) > 0 && small != IntPtr.Zero) _icon = small;
    }

    static void AddIcon()
    {
        var d = Data();
        d.uFlags = Native.NIF_MESSAGE | Native.NIF_ICON | Native.NIF_TIP | Native.NIF_SHOWTIP;
        if (!Native.Shell_NotifyIconW(Native.NIM_ADD, ref d)) Log.Warn("The tray icon couldn't be added (the taskbar may not be running yet).");
        d.uVersion = 4;
        Native.Shell_NotifyIconW(Native.NIM_SETVERSION, ref d);
    }

    static Native.NOTIFYICONDATAW Data()
    {
        var d = new Native.NOTIFYICONDATAW
        {
            cbSize = (uint)sizeof(Native.NOTIFYICONDATAW),
            hWnd = _hwnd,
            uID = 1,
            uCallbackMessage = WM_TRAY,
            hIcon = _icon,
        };
        SetTip(ref d, Tip);
        return d;
    }

    static string Tip = "Tether: ready for your phone";

    static void SetTip(ref Native.NOTIFYICONDATAW d, string text)
    {
        text = text.Length > 120 ? text[..120] : text;
        fixed (char* tip = d.szTip)
        {
            for (int i = 0; i < text.Length; i++) tip[i] = text[i];
            tip[text.Length] = '\0';
        }
    }

    /// <summary>Changes the tray tooltip ("Tether: 1 phone connected · keeping the PC awake").</summary>
    public static void SetStatus(string text)
    {
        if (text == Tip) return;
        Tip = text;
        if (_hwnd == IntPtr.Zero) return;
        Invoke(() =>
        {
            var d = Data();
            d.uFlags = Native.NIF_TIP | Native.NIF_SHOWTIP;
            Native.Shell_NotifyIconW(Native.NIM_MODIFY, ref d);
            return true;
        });
    }

    public static void Remove()
    {
        if (_hwnd == IntPtr.Zero) return;
        var d = Data();
        Native.Shell_NotifyIconW(Native.NIM_DELETE, ref d);
    }

    static void ShowMenu()
    {
        var menu = Native.CreatePopupMenu();
        Native.AppendMenuW(menu, 0, ID_OPEN, "Open Tether");
        Native.AppendMenuW(menu, 0, ID_PAIR, "Pair a phone…");
        Native.AppendMenuW(menu, 0, ID_LOG, "Open the log folder");
        Native.AppendMenuW(menu, 0x800, 0, null); // separator
        Native.AppendMenuW(menu, Config.Settings.StartWithWindows ? 0x8u : 0u, ID_STARTUP, "Start with Windows");
        Native.AppendMenuW(menu, 0x800, 0, null);
        Native.AppendMenuW(menu, 0, ID_QUIT, "Quit Tether");
        Native.GetCursorPos(out var pt);
        Native.SetForegroundWindow(_hwnd);
        int cmd = Native.TrackPopupMenu(menu, 0x100 /* return the choice */ | 0x20 /* open upwards from the taskbar */, pt.X, pt.Y, 0, _hwnd, IntPtr.Zero);
        Native.DestroyMenu(menu);
        switch (cmd)
        {
            case ID_OPEN: WindowLauncher.Open(); break;
            case ID_PAIR: WindowLauncher.Open("pair"); break;
            case ID_LOG: try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(Paths.Logs) { UseShellExecute = true }); } catch { } break;
            case ID_STARTUP: Startup.Set(!Config.Settings.StartWithWindows); break;
            case ID_QUIT: Program.Quit(); break;
        }
    }

    [UnmanagedCallersOnly]
    static IntPtr WndProc(IntPtr hwnd, uint msg, IntPtr w, IntPtr l)
    {
        try
        {
            if (msg == WM_RUN)
            {
                while (Jobs.TryDequeue(out var job)) job();
                return IntPtr.Zero;
            }
            if (msg == WM_TRAY)
            {
                int ev = (int)((long)l & 0xFFFF);
                if (ev == Native.WM_LBUTTONUP) WindowLauncher.Open();
                else if (ev == Native.WM_RBUTTONUP || ev == Native.WM_CONTEXTMENU) ShowMenu();
                return IntPtr.Zero;
            }
            if (msg == _taskbarCreated && _taskbarCreated != 0)
            {
                AddIcon(); // Explorer restarted
                return IntPtr.Zero;
            }
            if (msg == Native.WM_POWERBROADCAST)
            {
                int ev = (int)w;
                if (ev == Native.PBT_APMSUSPEND) Suspending?.Invoke();
                else if (ev == Native.PBT_APMRESUMEAUTOMATIC) Resumed?.Invoke();
                else if (ev == Native.PBT_APMRESUMESUSPEND) ResumedByUser?.Invoke();
                return (IntPtr)1;
            }
        }
        catch (Exception ex) { Log.Crash(ex, "handling a tray message"); }
        return Native.DefWindowProcW(hwnd, msg, w, l);
    }
}
