using System.Runtime.InteropServices;

namespace Tether.Agent;

/// <summary>The PC's clipboard: text and pictures, both ways.</summary>
public static unsafe class Clip
{
    static uint _pngFormat;

    static bool Open()
    {
        for (int i = 0; i < 10; i++)
        {
            if (Native.OpenClipboard(Tray.Handle)) return true;
            Thread.Sleep(30); // another program has it open for a moment
        }
        return false;
    }

    public static Task<ClipboardDto> Peek() => Tray.Invoke(() =>
    {
        long changed = Native.GetClipboardSequenceNumber();
        if (!Open()) return new ClipboardDto("busy", "", 0, 0, changed);
        try
        {
            if (Native.IsClipboardFormatAvailable(Native.CF_UNICODETEXT))
            {
                var text = ReadText();
                if (text != null) return new ClipboardDto("text", text.Length > 200_000 ? text[..200_000] : text, 0, 0, changed);
            }
            if (Native.IsClipboardFormatAvailable(Native.CF_DIB))
            {
                var h = Native.GetClipboardData(Native.CF_DIB);
                var p = (Native.BITMAPINFOHEADER*)Native.GlobalLock(h);
                try { if (p != null) return new ClipboardDto("image", "", p->biWidth, Math.Abs(p->biHeight), changed); }
                finally { Native.GlobalUnlock(h); }
            }
            return new ClipboardDto("empty", "", 0, 0, changed);
        }
        finally { Native.CloseClipboard(); }
    });

    static string? ReadText()
    {
        var h = Native.GetClipboardData(Native.CF_UNICODETEXT);
        if (h == IntPtr.Zero) return null;
        var p = Native.GlobalLock(h);
        try { return p == IntPtr.Zero ? null : Marshal.PtrToStringUni(p); }
        finally { Native.GlobalUnlock(h); }
    }

    /// <summary>The clipboard picture as a PNG, or null.</summary>
    public static Task<byte[]?> Image() => Tray.Invoke<byte[]?>(() =>
    {
        if (!Open()) return null;
        try
        {
            if (!Native.IsClipboardFormatAvailable(Native.CF_DIB)) return null;
            var h = Native.GetClipboardData(Native.CF_DIB);
            var p = (byte*)Native.GlobalLock(h);
            if (p == null) return null;
            try { return DibToPng(p, (long)(ulong)Native.GlobalSize(h)); }
            finally { Native.GlobalUnlock(h); }
        }
        finally { Native.CloseClipboard(); }
    });

    static byte[]? DibToPng(byte* p, long size)
    {
        var bi = (Native.BITMAPINFOHEADER*)p;
        int w = bi->biWidth, h = Math.Abs(bi->biHeight);
        bool bottomUp = bi->biHeight > 0;
        int bpp = bi->biBitCount;
        if (w <= 0 || h <= 0 || (bpp != 32 && bpp != 24)) return null;
        long offset = bi->biSize;
        if (bi->biCompression == 3 && bi->biSize == 40) offset += 12; // colour masks after a plain header
        offset += bi->biClrUsed * 4;
        int stride = ((w * bpp + 31) / 32) * 4;
        if (offset + (long)stride * h > size) return null;
        var bgra = new byte[w * h * 4];
        bool anyAlpha = false;
        for (int y = 0; y < h; y++)
        {
            byte* row = p + offset + (long)stride * (bottomUp ? h - 1 - y : y);
            for (int x = 0; x < w; x++)
            {
                int o = (y * w + x) * 4;
                byte* px = row + x * (bpp / 8);
                bgra[o] = px[0]; bgra[o + 1] = px[1]; bgra[o + 2] = px[2];
                bgra[o + 3] = bpp == 32 ? px[3] : (byte)255;
                if (bpp == 32 && px[3] != 0) anyAlpha = true;
            }
        }
        return Png.FromBgra(bgra, w, h, premultiplied: false, ignoreAlpha: bpp == 32 && !anyAlpha);
    }

    public static Task<bool> SetText(string text) => Tray.Invoke(() =>
    {
        if (!Open()) return false;
        try
        {
            Native.EmptyClipboard();
            var bytes = (text.Length + 1) * 2;
            var mem = Native.GlobalAlloc(Native.GMEM_MOVEABLE, (UIntPtr)bytes);
            var dst = (char*)Native.GlobalLock(mem);
            for (int i = 0; i < text.Length; i++) dst[i] = text[i];
            dst[text.Length] = '\0';
            Native.GlobalUnlock(mem);
            if (Native.SetClipboardData(Native.CF_UNICODETEXT, mem) == IntPtr.Zero) { Native.GlobalFree(mem); return false; }
            return true;
        }
        finally { Native.CloseClipboard(); }
    });

    /// <summary>Puts a picture on the clipboard from top-down RGBA pixels (as a bitmap, and as PNG for apps that take it).</summary>
    public static Task<bool> SetImage(byte[] rgba, int w, int h) => Tray.Invoke(() =>
    {
        if (w <= 0 || h <= 0 || rgba.Length < w * h * 4) return false;
        if (!Open()) return false;
        try
        {
            Native.EmptyClipboard();
            int header = sizeof(Native.BITMAPINFOHEADER);
            int bytes = header + w * h * 4;
            var mem = Native.GlobalAlloc(Native.GMEM_MOVEABLE, (UIntPtr)bytes);
            var dst = (byte*)Native.GlobalLock(mem);
            var bi = (Native.BITMAPINFOHEADER*)dst;
            *bi = new Native.BITMAPINFOHEADER { biSize = (uint)header, biWidth = w, biHeight = h, biPlanes = 1, biBitCount = 32, biSizeImage = (uint)(w * h * 4) };
            byte* px = dst + header;
            for (int y = 0; y < h; y++)
            {
                int srcRow = (h - 1 - y) * w * 4; // bitmaps are stored bottom-up
                for (int x = 0; x < w; x++)
                {
                    int s = srcRow + x * 4, d = (y * w + x) * 4;
                    px[d] = rgba[s + 2]; px[d + 1] = rgba[s + 1]; px[d + 2] = rgba[s]; px[d + 3] = rgba[s + 3];
                }
            }
            Native.GlobalUnlock(mem);
            if (Native.SetClipboardData(Native.CF_DIB, mem) == IntPtr.Zero) { Native.GlobalFree(mem); return false; }

            if (_pngFormat == 0) _pngFormat = Native.RegisterClipboardFormatW("PNG");
            var png = Png.Encode(rgba, w, h);
            var pm = Native.GlobalAlloc(Native.GMEM_MOVEABLE, (UIntPtr)png.Length);
            var pd = (byte*)Native.GlobalLock(pm);
            Marshal.Copy(png, 0, (IntPtr)pd, png.Length);
            Native.GlobalUnlock(pm);
            if (Native.SetClipboardData(_pngFormat, pm) == IntPtr.Zero) Native.GlobalFree(pm);
            return true;
        }
        finally { Native.CloseClipboard(); }
    });
}
