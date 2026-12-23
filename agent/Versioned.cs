using System.Diagnostics;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Tether.Agent;

/// <summary>
/// Some programs live in a folder named after their version, so every update moves them:
/// Claude from the Microsoft Store (WindowsApps\Claude_1.2.3.0_x64__…\app\claude.exe) or its older
/// installer (AnthropicClaude\app-1.2.3\claude.exe). Tether follows them to the new folder.
/// </summary>
public static partial class Versioned
{
    [GeneratedRegex(@"^(?<pre>|.*?[-_ vV])(?<ver>\d+(?:\.\d+){1,3})(?<post>(?:[-_ ].*)?)$")]
    private static partial Regex Seg();

    static bool Split(string seg, out string pre, out string ver, out string post)
    {
        var m = Seg().Match(seg);
        pre = m.Groups["pre"].Value;
        ver = m.Groups["ver"].Value;
        post = m.Groups["post"].Value;
        return m.Success;
    }

    /// <summary>The path with version numbers in folder names left out, to compare one copy with the next.</summary>
    public static string Key(string path)
    {
        if (string.IsNullOrEmpty(path)) return "";
        var parts = path.Replace('/', '\\').Split('\\');
        for (int i = 0; i < parts.Length - 1; i++)
            if (Split(parts[i], out var pre, out _, out var post)) parts[i] = pre + "*" + post;
        return string.Join('\\', parts).ToLowerInvariant();
    }

    public static bool Same(string a, string b) =>
        a.Length > 0 && b.Length > 0 && (a.Equals(b, StringComparison.OrdinalIgnoreCase) || Key(a) == Key(b));

    /// <summary>Where a program that has moved to a newer version's folder is now, or null.</summary>
    public static string? Heal(string path)
    {
        if (string.IsNullOrEmpty(path) || path.StartsWith("shell:", StringComparison.OrdinalIgnoreCase)) return null;
        if (File.Exists(path)) return path;
        try
        {
            var parts = path.Replace('/', '\\').Split('\\');
            // Microsoft Store apps: Windows doesn't let us list WindowsApps, so ask it where the package is now.
            int wa = Array.FindIndex(parts, p => p.Equals("WindowsApps", StringComparison.OrdinalIgnoreCase));
            if (wa >= 0 && wa + 1 < parts.Length)
            {
                var full = parts[wa + 1];
                var name = full.Split('_')[0];
                var publisher = full.Contains("__") ? full[(full.LastIndexOf("__", StringComparison.Ordinal) + 2)..] : "";
                var loc = Ps($"$p = Get-AppxPackage -Name '{name.Replace("'", "''")}' | Where-Object {{ '{publisher}' -eq '' -or $_.PublisherId -eq '{publisher}' }} | Sort-Object {{ [version]$_.Version }} -Descending | Select-Object -First 1; if ($p) {{ $p.InstallLocation }}", 15000)?.Trim();
                if (!string.IsNullOrEmpty(loc))
                {
                    var moved = Path.Combine(new[] { loc }.Concat(parts.Skip(wa + 2)).ToArray());
                    if (File.Exists(moved)) return moved;
                }
                return null;
            }
            // Anything else: look beside the old version's folder for newer ones.
            for (int i = 1; i < parts.Length - 1; i++)
            {
                if (!Split(parts[i], out var pre, out _, out var post)) continue;
                var parent = string.Join('\\', parts.Take(i));
                if (parent.EndsWith(':')) parent += "\\";
                if (!Directory.Exists(parent)) break;
                var rest = parts.Skip(i + 1).ToArray();
                var best = Directory.EnumerateDirectories(parent)
                    .Select(d => (Dir: d, Ok: Split(Path.GetFileName(d), out var p2, out var v2, out var q2) && p2.Equals(pre, StringComparison.OrdinalIgnoreCase) && q2.Equals(post, StringComparison.OrdinalIgnoreCase), V: Version.TryParse(Ver(Path.GetFileName(d)), out var v) ? v : new Version()))
                    .Where(x => x.Ok)
                    .OrderByDescending(x => x.V)
                    .Select(x => Path.Combine(new[] { x.Dir }.Concat(rest).ToArray()))
                    .FirstOrDefault(File.Exists);
                if (best != null) return best;
            }
        }
        catch (Exception ex) { Log.Warn($"Looking for a newer copy of {path} failed: {ex.Message}"); }
        return null;
    }

    static string Ver(string seg) => Split(seg, out _, out var v, out _) ? v : "";

    /// <summary>Runs a short PowerShell script with no window and returns what it printed (UTF-8), or null.</summary>
    public static string? Ps(string script, int timeoutMs)
    {
        try
        {
            var full = "[Console]::OutputEncoding = [Text.Encoding]::UTF8; $ProgressPreference = 'SilentlyContinue'; " + script;
            var psi = new ProcessStartInfo("powershell.exe",
                "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand " + Convert.ToBase64String(Encoding.Unicode.GetBytes(full)))
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8,
            };
            using var p = Process.Start(psi);
            if (p == null) return null;
            var output = p.StandardOutput.ReadToEndAsync();
            _ = p.StandardError.ReadToEndAsync();
            if (!p.WaitForExit(timeoutMs)) { try { p.Kill(true); } catch { } return null; }
            return output.Result;
        }
        catch (Exception ex)
        {
            Log.Warn($"PowerShell couldn't run: {ex.Message}");
            return null;
        }
    }

    /// <summary>
    /// Microsoft Store apps in the Start menu (Claude, for one). They have no shortcut file, so they
    /// open by their app ID (shell:AppsFolder\…); the program is read from the package's manifest.
    /// </summary>
    public static List<StartMenuItem> PackagedApps()
    {
        const string script = """
            $pk = @{}; Get-AppxPackage | ForEach-Object { $pk[$_.PackageFamilyName] = $_ }
            $out = foreach ($s in (Get-StartApps | Where-Object { $_.AppID -like '*!*' })) {
              $fam, $id = $s.AppID -split '!', 2; $p = $pk[$fam]; $exe = ''
              if ($p -and $p.InstallLocation -and -not $p.IsFramework) {
                try {
                  [xml]$m = Get-Content -LiteralPath (Join-Path $p.InstallLocation 'AppxManifest.xml') -Raw
                  $a = @($m.Package.Applications.Application) | Where-Object { $_.Id -eq $id } | Select-Object -First 1
                  if ($a -and $a.Executable) { $exe = Join-Path $p.InstallLocation $a.Executable }
                } catch {}
              }
              if ($exe) { [pscustomobject]@{ n = $s.Name; id = $s.AppID; exe = $exe } }
            }
            ConvertTo-Json -Compress -InputObject @($out)
            """;
        var list = new List<StartMenuItem>();
        var json = Ps(script, 30000);
        if (string.IsNullOrWhiteSpace(json)) return list;
        try
        {
            using var doc = JsonDocument.Parse(json.Trim().TrimStart('\uFEFF'));
            foreach (var e in doc.RootElement.EnumerateArray())
            {
                string S(string k) => e.TryGetProperty(k, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() ?? "" : "";
                var (name, id, exe) = (S("n"), S("id"), S("exe"));
                if (name.Length == 0 || id.Length == 0 || !exe.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) continue;
                list.Add(new StartMenuItem(name, "shell:AppsFolder\\" + id, exe));
            }
        }
        catch (Exception ex) { Log.Warn($"The Microsoft Store apps list couldn't be read: {ex.Message}"); }
        return list;
    }
}
