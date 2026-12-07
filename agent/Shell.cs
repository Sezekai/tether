using System.Collections.Concurrent;
using System.Runtime.InteropServices;

namespace Tether.Agent;

/// <summary>
/// Windows Shell work that needs COM: thumbnails and icons (the same ones Explorer shows),
/// reading Start-menu shortcuts, and sending files to the Recycle Bin. Runs on two
/// single-threaded workers so nothing blocks the server.
/// </summary>
public static unsafe class Shell
{
    [StructLayout(LayoutKind.Sequential)] struct SIZE { public int cx, cy; }

    static readonly BlockingCollection<Action> Queue = new();
    static bool _started;

    static void Start()
    {
        if (_started) return;
        _started = true;
        for (int i = 0; i < 2; i++)
        {
            var t = new Thread(() =>
            {
                Native.CoInitializeEx(IntPtr.Zero, 2); // single-threaded apartment
                foreach (var job in Queue.GetConsumingEnumerable())
                {
                    try { job(); } catch (Exception ex) { Log.Warn($"Shell job failed: {ex.Message}"); }
                }
            }) { IsBackground = true, Name = $"shell-{i}" };
            t.SetApartmentState(ApartmentState.STA);
            t.Start();
        }
    }

    static Task<T> Run<T>(Func<T> work)
    {
        Start();
        var tcs = new TaskCompletionSource<T>(TaskCreationOptions.RunContinuationsAsynchronously);
        Queue.Add(() =>
        {
            try { tcs.SetResult(work()); } catch (Exception ex) { tcs.SetException(ex); }
        });
        return tcs.Task;
    }

    // ---------- Thumbnails and icons ----------

    static Guid IID_IShellItemImageFactory = new("bcc18b79-ba16-442f-80c4-8a59c30c463b");

    /// <summary>A PNG thumbnail of a file or folder, or its icon. Null when Windows has nothing.</summary>
    public static Task<byte[]?> Thumbnail(string path, int size, bool iconOnly) => Run(() => ThumbnailNow(path, size, iconOnly));

    static byte[]? ThumbnailNow(string path, int size, bool iconOnly)
    {
        size = Math.Clamp(size, 16, 512);
        if (Native.SHCreateItemFromParsingName(path, IntPtr.Zero, ref IID_IShellItemImageFactory, out var factory) != 0 || factory == IntPtr.Zero)
            return null;
        IntPtr hbmp = IntPtr.Zero;
        try
        {
            var getImage = (delegate* unmanaged[Stdcall]<IntPtr, SIZE, int, IntPtr*, int>)Native.Slot(factory, 3);
            int flags = iconOnly ? 0x4 : 0x0; // ICONONLY, or thumbnail with icon fallback
            var hr = getImage(factory, new SIZE { cx = size, cy = size }, flags, &hbmp);
            if (hr != 0 || hbmp == IntPtr.Zero) return null;
            return BitmapToPng(hbmp);
        }
        finally
        {
            if (hbmp != IntPtr.Zero) Native.DeleteObject(hbmp);
            Native.Release(factory);
        }
    }

    public static byte[]? BitmapToPng(IntPtr hbmp)
    {
        if (Native.GetObjectW(hbmp, sizeof(Native.BITMAP), out var bm) == 0) return null;
        int w = bm.bmWidth, h = Math.Abs(bm.bmHeight);
        if (w <= 0 || h <= 0) return null;
        var bi = new Native.BITMAPINFOHEADER { biSize = (uint)sizeof(Native.BITMAPINFOHEADER), biWidth = w, biHeight = -h, biPlanes = 1, biBitCount = 32 };
        var bgra = new byte[w * h * 4];
        var dc = Native.CreateCompatibleDC(IntPtr.Zero);
        try
        {
            fixed (byte* p = bgra)
                if (Native.GetDIBits(dc, hbmp, 0, (uint)h, p, ref bi, 0) == 0) return null;
        }
        finally { Native.DeleteDC(dc); }
        return Png.FromBgra(bgra, w, h, premultiplied: true, ignoreAlpha: false);
    }

    // ---------- Shortcuts ----------

    static Guid CLSID_ShellLink = new("00021401-0000-0000-C000-000000000046");
    static Guid IID_IShellLinkW = new("000214F9-0000-0000-C000-000000000046");
    static Guid IID_IPersistFile = new("0000010b-0000-0000-C000-000000000046");

    /// <summary>The program and arguments a .lnk shortcut points at ("" when it points at something else, like a Store app).</summary>
    public static Task<(string Target, string Args)> ReadShortcut(string lnk) => Run(() => ReadShortcutNow(lnk));

    static (string, string) ReadShortcutNow(string lnk)
    {
        if (Native.CoCreateInstance(ref CLSID_ShellLink, IntPtr.Zero, 1, ref IID_IShellLinkW, out var link) != 0) return ("", "");
        IntPtr pf = IntPtr.Zero;
        try
        {
            var qi = (delegate* unmanaged[Stdcall]<IntPtr, Guid*, IntPtr*, int>)Native.Slot(link, 0);
            fixed (Guid* iid = &IID_IPersistFile)
                if (qi(link, iid, &pf) != 0) return ("", "");
            var load = (delegate* unmanaged[Stdcall]<IntPtr, char*, uint, int>)Native.Slot(pf, 5);
            fixed (char* p = lnk)
                if (load(pf, p, 0) != 0) return ("", "");
            var buf = stackalloc char[1024];
            var getPath = (delegate* unmanaged[Stdcall]<IntPtr, char*, int, IntPtr, uint, int>)Native.Slot(link, 3);
            string target = getPath(link, buf, 1024, IntPtr.Zero, 0) == 0 ? new string(buf) : "";
            var argBuf = stackalloc char[2048];
            var getArgs = (delegate* unmanaged[Stdcall]<IntPtr, char*, int, int>)Native.Slot(link, 10);
            string args = getArgs(link, argBuf, 2048) == 0 ? new string(argBuf) : "";
            return (target, args);
        }
        finally
        {
            Native.Release(pf);
            Native.Release(link);
        }
    }

    /// <summary>Makes a .lnk shortcut (used for the Startup folder).</summary>
    public static Task<bool> CreateShortcut(string lnk, string target, string args, string workDir) => Run(() =>
    {
        if (Native.CoCreateInstance(ref CLSID_ShellLink, IntPtr.Zero, 1, ref IID_IShellLinkW, out var link) != 0) return false;
        IntPtr pf = IntPtr.Zero;
        try
        {
            fixed (char* t = target)
                if (((delegate* unmanaged[Stdcall]<IntPtr, char*, int>)Native.Slot(link, 20))(link, t) != 0) return false;
            fixed (char* a = args) ((delegate* unmanaged[Stdcall]<IntPtr, char*, int>)Native.Slot(link, 11))(link, a);
            fixed (char* w = workDir) ((delegate* unmanaged[Stdcall]<IntPtr, char*, int>)Native.Slot(link, 9))(link, w);
            var qi = (delegate* unmanaged[Stdcall]<IntPtr, Guid*, IntPtr*, int>)Native.Slot(link, 0);
            fixed (Guid* iid = &IID_IPersistFile)
                if (qi(link, iid, &pf) != 0) return false;
            Directory.CreateDirectory(Path.GetDirectoryName(lnk)!);
            fixed (char* p = lnk)
                return ((delegate* unmanaged[Stdcall]<IntPtr, char*, int, int>)Native.Slot(pf, 6))(pf, p, 1) == 0;
        }
        finally
        {
            Native.Release(pf);
            Native.Release(link);
        }
    });

    // ---------- Recycle Bin ----------

    /// <summary>
    /// Sends files to the Recycle Bin. Only on local drives, because elsewhere Windows may delete
    /// permanently instead, which Tether never does. If Windows would have to delete something
    /// permanently (too big for the bin), it asks on the PC screen first.
    /// </summary>
    public static Task<(bool Ok, string Message)> Recycle(List<string> paths) => Run(() =>
    {
        foreach (var p in paths)
        {
            var root = Path.GetPathRoot(p);
            if (string.IsNullOrEmpty(root) || root.StartsWith(@"\\")) return (false, $"\"{Path.GetFileName(p)}\" is on a network location, which has no Recycle Bin, so it wasn't removed.");
            var kind = new DriveInfo(root).DriveType;
            if (kind is not (DriveType.Fixed or DriveType.Removable)) return (false, $"\"{Path.GetFileName(p)}\" is on a drive without a Recycle Bin, so it wasn't removed.");
        }
        var from = Marshal.StringToHGlobalUni(string.Join('\0', paths) + "\0\0");
        try
        {
            var op = new Native.SHFILEOPSTRUCTW
            {
                wFunc = Native.FO_DELETE,
                pFrom = from,
                fFlags = (ushort)(Native.FOF_ALLOWUNDO | Native.FOF_NOCONFIRMATION | Native.FOF_SILENT | Native.FOF_NOERRORUI | Native.FOF_WANTNUKEWARNING),
            };
            int r = Native.SHFileOperationW(ref op);
            if (r != 0) return (false, $"Windows couldn't move it to the Recycle Bin (code {r}). Nothing was removed permanently.");
            if (op.fAnyOperationsAborted != 0) return (false, "It was cancelled on the PC, so nothing was removed.");
            return (true, paths.Count == 1 ? "Sent to the Recycle Bin." : $"Sent {paths.Count} items to the Recycle Bin.");
        }
        finally { Marshal.FreeHGlobal(from); }
    });
}
