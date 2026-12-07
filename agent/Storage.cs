using System.Diagnostics;

namespace Tether.Agent;

/// <summary>Settings → Storage and Settings → Reset (STANDARDS.md section 3 and 6).</summary>
public static class Storage
{
    /// <summary>Copies the data folder to a new place, checks the copy, switches to it, then removes the old copy.</summary>
    public static (bool, string) MoveData(string to)
    {
        try
        {
            to = Path.GetFullPath(to.Trim());
            if (Environment.GetEnvironmentVariable("TETHER_DATA") != null) return (false, "The data folder is set by TETHER_DATA here, so it can't be moved.");
            var from = Paths.Data;
            if (to.Equals(from, StringComparison.OrdinalIgnoreCase)) return (false, "That's where it is already.");
            if (to.StartsWith(from + "\\", StringComparison.OrdinalIgnoreCase)) return (false, "It can't be moved inside itself.");
            if (Directory.Exists(to) && Directory.EnumerateFileSystemEntries(to).Any()) to = Path.Combine(to, "Tether");
            if (Directory.Exists(to) && Directory.EnumerateFileSystemEntries(to).Any()) return (false, $"{to} isn't empty. Choose an empty folder.");
            Directory.CreateDirectory(to);

            var files = Directory.GetFiles(from, "*", SearchOption.AllDirectories).Where(f => !f.EndsWith(".log")).ToList();
            foreach (var f in files)
            {
                var rel = Path.GetRelativePath(from, f);
                var dest = Path.Combine(to, rel);
                Directory.CreateDirectory(Path.GetDirectoryName(dest)!);
                File.Copy(f, dest);
            }
            // Check the copy: same files, same sizes.
            foreach (var f in files)
            {
                var dest = Path.Combine(to, Path.GetRelativePath(from, f));
                if (!File.Exists(dest) || new FileInfo(dest).Length != new FileInfo(f).Length)
                    return (false, $"The copy of {Path.GetFileName(f)} didn't match, so nothing was switched. The copy in {to} can be removed.");
            }
            Directory.CreateDirectory(Paths.DefaultData);
            Paths.WriteAllTextSafe(Paths.PointerFile, to);
            Log.Info($"Data folder moved to {to}. Tether will use it from its next start; restarting now.");
            // The old copy is Tether's own data, not the owner's files, so a normal delete is fine.
            foreach (var f in files)
            {
                if (Path.GetFileName(f).Equals("data-location.txt", StringComparison.OrdinalIgnoreCase)) continue;
                try { File.Delete(f); } catch { }
            }
            Program.Restart();
            return (true, $"Moved to {to}. Tether is restarting to use it.");
        }
        catch (Exception ex) { return (false, $"The move didn't finish: {ex.Message}. Tether is still using the old folder."); }
    }

    public static (bool, string) ClearLogs()
    {
        int n = 0;
        foreach (var f in Directory.GetFiles(Paths.Logs))
        {
            if (f.Equals(Log.CurrentFile, StringComparison.OrdinalIgnoreCase)) continue;
            try { File.Delete(f); n++; } catch { }
        }
        return (true, $"Cleared {n} old log files.");
    }

    public static (bool, string) Reset(string part)
    {
        switch (part)
        {
            case "settings":
                var keepId = Config.Settings.PcId;
                var keepStartup = Config.Settings.StartWithWindows;
                Config.Settings.PcName = Environment.MachineName;
                Config.Settings.SleepAgainEnabled = true;
                Config.Settings.SleepAgainMinutes = 10;
                Config.Settings.VisibleFolders = new();
                Config.Settings.HiddenFolders = Config.DefaultHidden();
                Config.Settings.PcId = keepId;
                Config.Settings.StartWithWindows = keepStartup;
                Config.SaveSettings();
                return (true, "Settings are back to their defaults. Your apps and paired phones were kept.");
            case "apps":
                Config.Apps.Clear();
                Config.SaveApps();
                return (true, "The app list was cleared. The programs themselves weren't touched.");
            case "phones":
                Config.Devices.Clear();
                Config.SaveDevices();
                return (true, "All phones were forgotten. Each needs pairing again.");
            case "movelog":
                try { var f = Paths.DataFile("move-log.json"); if (File.Exists(f)) File.Delete(f); } catch { }
                return (true, "The move log was cleared. Earlier moves can no longer be undone from Tether.");
            default:
                return (false, "Tether doesn't know that part.");
        }
    }

    /// <summary>Adds a Windows Firewall rule for Tether on private networks. Windows asks for permission first.</summary>
    public static (bool, string) AllowThroughFirewall()
    {
        try
        {
            var exe = Environment.ProcessPath ?? "";
            var args = $"advfirewall firewall add rule name=\"Tether\" dir=in action=allow program=\"{exe}\" enable=yes profile=private";
            var psi = new ProcessStartInfo("netsh.exe", args) { UseShellExecute = true, Verb = "runas", WindowStyle = ProcessWindowStyle.Hidden };
            using var p = Process.Start(psi);
            p?.WaitForExit(15000);
            bool ok = p?.ExitCode == 0;
            Log.Info(ok ? "Added a firewall rule so the phone can reach Tether on private networks." : "The firewall rule wasn't added.");
            return (ok, ok ? "Done: your phone can reach Tether on your home network." : "The firewall rule wasn't added (permission may have been declined).");
        }
        catch (Exception ex) { return (false, $"Windows didn't allow it: {ex.Message}"); }
    }
}
