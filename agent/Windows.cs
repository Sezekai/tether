using System.Runtime.InteropServices;

namespace Tether.Agent;

/// <summary>Finding, closing and raising a program's windows.</summary>
public static unsafe class Windows
{
    [ThreadStatic] static List<(IntPtr Hwnd, int Pid)>? _found;

    [UnmanagedCallersOnly]
    static int Collect(IntPtr hwnd, IntPtr l)
    {
        Native.GetWindowThreadProcessId(hwnd, out var pid);
        _found?.Add((hwnd, (int)pid));
        return 1;
    }

    static List<(IntPtr Hwnd, int Pid)> All()
    {
        _found = new List<(IntPtr, int)>();
        Native.EnumWindows(&Collect, IntPtr.Zero);
        var list = _found;
        _found = null;
        return list;
    }

    const int GWL_STYLE = -16, GWL_EXSTYLE = -20;
    const int WS_CAPTION = 0x00C00000, WS_EX_TOOLWINDOW = 0x80;
    const uint GW_OWNER = 4;

    /// <summary>The program's main windows: top-level, not owned, with a title bar or visible.</summary>
    public static List<IntPtr> MainWindows(ICollection<int> pids)
    {
        var result = new List<IntPtr>();
        foreach (var (h, pid) in All())
        {
            if (!pids.Contains(pid)) continue;
            if (Native.GetWindow(h, GW_OWNER) != IntPtr.Zero) continue;
            int style = Native.GetWindowLongW(h, GWL_STYLE), ex = Native.GetWindowLongW(h, GWL_EXSTYLE);
            if ((ex & WS_EX_TOOLWINDOW) != 0) continue;
            bool visible = Native.IsWindowVisible(h);
            if (!visible && (style & WS_CAPTION) != WS_CAPTION) continue;
            if (!visible && Native.GetWindowTextLengthW(h) == 0) continue;
            result.Add(h);
        }
        return result;
    }

    public static bool HasVisibleWindow(ICollection<int> pids) => MainWindows(pids).Any(Native.IsWindowVisible);

    /// <summary>Asks the program to close, the same as clicking its X. It can save first.</summary>
    public static int AskToClose(ICollection<int> pids)
    {
        var wins = MainWindows(pids);
        foreach (var h in wins) Native.PostMessageW(h, Native.WM_CLOSE, IntPtr.Zero, IntPtr.Zero);
        return wins.Count;
    }

    public static void BringToFront(int pid)
    {
        foreach (var h in MainWindows(new[] { pid }))
        {
            if (Native.IsIconic(h)) Native.ShowWindow(h, 9); // restore
            else Native.ShowWindow(h, 5);
            Native.SetForegroundWindow(h);
            return;
        }
    }
}
