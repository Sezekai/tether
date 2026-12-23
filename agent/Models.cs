using System.Text.Json.Serialization;

namespace Tether.Agent;

// ---------- Stored on disk ----------

public sealed class Settings
{
    public string PcName { get; set; } = Environment.MachineName;
    public int Port { get; set; } = 47821;
    public bool StartWithWindows { get; set; } = true;
    public bool SleepAgainEnabled { get; set; } = true;
    public int SleepAgainMinutes { get; set; } = 10;
    /// <summary>Folders the phone may see. Empty means every drive.</summary>
    public List<string> VisibleFolders { get; set; } = new();
    /// <summary>Folders always hidden from the phone (Windows, program folders…).</summary>
    public List<string> HiddenFolders { get; set; } = new();
    public bool FirstRunDone { get; set; }
    /// <summary>Extra folders to look in for your apps (besides the one Tether sits in).</summary>
    public List<string> AppFolders { get; set; } = new();
    /// <summary>Found apps you chose "Not now" for.</summary>
    public List<string> DismissedFound { get; set; } = new();
    public string PcId { get; set; } = Guid.NewGuid().ToString("N")[..12];
}

public sealed class AppEntry
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N")[..10];
    public string Name { get; set; } = "";
    /// <summary>What gets started: an .exe, or a shortcut (.lnk) from the Start menu.</summary>
    public string Path { get; set; } = "";
    public string Args { get; set; } = "";
    /// <summary>The program that runs, used to tell whether the app is open.</summary>
    public string Exe { get; set; } = "";
    /// <summary>When the app counts as ready: "window" (its window is up), "port" (its server answers) or "process".</summary>
    public string Readiness { get; set; } = "window";
    public int Port { get; set; }
    /// <summary>"running", "connected" (while something on the network is connected to it) or "never".</summary>
    public string KeepAwake { get; set; } = "connected";
    /// <summary>Close after this many minutes with nothing connected, when Tether opened it. 0 = off.</summary>
    public int AutoCloseMinutes { get; set; }
    public List<int> LaunchTimesMs { get; set; } = new();
    public int Order { get; set; }
}

public sealed class Device
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N")[..10];
    public string Name { get; set; } = "Phone";
    public string TokenHash { get; set; } = "";
    public long PairedAt { get; set; }
    public long LastSeen { get; set; }
    public string LastIp { get; set; } = "";
}

public sealed class MoveLogEntry
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N")[..10];
    public long Time { get; set; }
    public string Kind { get; set; } = "move"; // move | rename
    public string From { get; set; } = "";
    public string To { get; set; } = "";
    public bool Undone { get; set; }
}

// ---------- Over the network ----------

public sealed record HelloDto(string App, string Id, string Name, string Version, int Port, bool CanPair);
public sealed record PairRequest(string Code, string Device);
public sealed record PairResult(string Token, string DeviceId, string PcId, string PcName, List<string> Macs, int Port, string Version);
public sealed record OkDto(bool Ok, string Message);
public sealed record ErrorDto(string Error);
public sealed record PairCodeDto(string Code, long ExpiresAt);

public sealed record InfoDto(
    string PcId, string PcName, string Version, List<string> Macs, string User, long UptimeMs,
    bool WokeRemotely, bool KeepingAwake, string KeepAwakeReason, int SleepAgainInSeconds,
    List<DeviceDto> Devices, Settings Settings, string Root, string Data, bool IsLocal);

public sealed record DeviceDto(string Id, string Name, long PairedAt, long LastSeen, string LastIp, bool Active);

public sealed record LaunchDto(long ElapsedMs, long ExpectedMs, string Step, int Pct, string Message, bool Failed);

public sealed record AppDto(
    string Id, string Name, string Path, string Args, string Exe, string Readiness, int Port, string KeepAwake,
    int AutoCloseMinutes, int Order, string State, List<int> Pids, double CpuPct, double RamMb, bool OpenedByTether,
    int Connections, double IdleMinutes, LaunchDto? Launch, string CloseMessage, bool ExeFound);

public sealed record AppEditDto(
    string? Id, string Name, string Path, string Args, string Exe, string Readiness, int Port, string KeepAwake,
    int AutoCloseMinutes);

public sealed record CloseRequest(bool Force);

/// <summary>One app's (or Tether's own) version, newest release, and the update in progress.</summary>
public sealed record UpdateDto(
    string Id, string Name, bool Supported, string Reason, string Installed, string Latest, bool Available, long Size,
    string Notes, string Page, long CheckedAt, string CheckError, string Phase, string Step, long Received, long Total,
    long ElapsedMs, long LeftMs, double BytesPerSec, string Message, bool Running, bool CanQuit);
public sealed record UpdateRequest(bool Force, bool? Reopen);
public sealed record StartMenuItem(string Name, string Path, string Target);

/// <summary>An app Tether found on the PC: "new" (not in the list) or "moved" (a new place for AppId).</summary>
public sealed record FoundAppDto(string Key, string Name, string Path, string Exe, string Folder, string Version, string Repo,
    string Kind, string AppId, string AppName);
public sealed record FoundDto(List<FoundAppDto> Items, bool Scanning, long ScannedAt, List<string> Folders);
public sealed record KeyRequest(string Key);

public sealed record GpuDto(string Name, double Load, double MemUsedMb, double MemTotalMb, double TempC);
public sealed record BatteryDto(bool HasBattery, int Percent, bool PluggedIn, bool Charging);
public sealed record DriveDto(string Name, string Path, string Label, long Free, long Total, string Kind, bool Ready);
public sealed record SystemDto(
    string CpuName, double Cpu, int Cores, double RamUsedMb, double RamTotalMb, GpuDto? Gpu,
    double DiskReadBps, double DiskWriteBps, double DiskActivePct, double NetDownBps, double NetUpBps,
    BatteryDto Battery, long UptimeMs, List<double> CpuHistory, List<double> RamHistory, List<double> GpuHistory,
    List<double> NetDownHistory, List<double> NetUpHistory, List<double> DiskHistory, List<DriveDto> Drives);

public sealed record ProcDto(int Pid, string Name, double CpuPct, double RamMb, string AppId, bool Protected, string Path);
public sealed record EndRequest(bool Force);

public sealed record FileEntry(string Name, string Path, bool Dir, long Size, long Modified, string Ext);
public sealed record FolderDto(string Path, string Parent, List<FileEntry> Entries, int Hidden);
public sealed record RootsDto(List<DriveDto> Drives, List<FileEntry> Folders);
public sealed record PathRequest(string Path);
public sealed record PathsRequest(List<string> Paths);
public sealed record RenameRequest(string Path, string NewName);
public sealed record MoveRequest(List<string> Paths, string Dest);
public sealed record MkdirRequest(string Dir, string Name);
public sealed record UndoRequest(string? Id);
public sealed record UrlRequest(string Url);
public sealed record SearchLine(string Type, string? Path, string? Name, bool Dir, long Size, long Modified, string? Ext,
    int Folders, int Hits, long ElapsedMs, string? Current, bool Done);

public sealed record ClipboardDto(string Kind, string Text, int Width, int Height, long Changed);
public sealed record TextRequest(string Text);

public sealed record SettingsPatch(
    string? PcName, bool? StartWithWindows, bool? SleepAgainEnabled, int? SleepAgainMinutes,
    List<string>? VisibleFolders, List<string>? HiddenFolders);

public sealed record StorageItem(string What, string Path, long Size, bool CanMove, bool CanClear);
public sealed record MoveStorageRequest(string To);

[JsonSourceGenerationOptions(PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase, WriteIndented = false,
    DefaultIgnoreCondition = JsonIgnoreCondition.Never)]
[JsonSerializable(typeof(Settings))]
[JsonSerializable(typeof(List<AppEntry>))]
[JsonSerializable(typeof(List<Device>))]
[JsonSerializable(typeof(List<MoveLogEntry>))]
[JsonSerializable(typeof(HelloDto))]
[JsonSerializable(typeof(PairRequest))]
[JsonSerializable(typeof(PairResult))]
[JsonSerializable(typeof(OkDto))]
[JsonSerializable(typeof(ErrorDto))]
[JsonSerializable(typeof(PairCodeDto))]
[JsonSerializable(typeof(InfoDto))]
[JsonSerializable(typeof(List<AppDto>))]
[JsonSerializable(typeof(AppDto))]
[JsonSerializable(typeof(AppEditDto))]
[JsonSerializable(typeof(CloseRequest))]
[JsonSerializable(typeof(List<UpdateDto>))]
[JsonSerializable(typeof(UpdateRequest))]
[JsonSerializable(typeof(List<StartMenuItem>))]
[JsonSerializable(typeof(FoundDto))]
[JsonSerializable(typeof(KeyRequest))]
[JsonSerializable(typeof(SystemDto))]
[JsonSerializable(typeof(List<ProcDto>))]
[JsonSerializable(typeof(EndRequest))]
[JsonSerializable(typeof(FolderDto))]
[JsonSerializable(typeof(RootsDto))]
[JsonSerializable(typeof(PathRequest))]
[JsonSerializable(typeof(PathsRequest))]
[JsonSerializable(typeof(RenameRequest))]
[JsonSerializable(typeof(MoveRequest))]
[JsonSerializable(typeof(MkdirRequest))]
[JsonSerializable(typeof(UndoRequest))]
[JsonSerializable(typeof(UrlRequest))]
[JsonSerializable(typeof(SearchLine))]
[JsonSerializable(typeof(ClipboardDto))]
[JsonSerializable(typeof(TextRequest))]
[JsonSerializable(typeof(SettingsPatch))]
[JsonSerializable(typeof(List<StorageItem>))]
[JsonSerializable(typeof(MoveStorageRequest))]
[JsonSerializable(typeof(List<LogLine>))]
[JsonSerializable(typeof(FileEntry))]
public partial class J : JsonSerializerContext { }
