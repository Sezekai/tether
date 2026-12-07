using System.Net.NetworkInformation;
using System.Runtime.InteropServices;

namespace Tether.Agent;

/// <summary>
/// The phone's Task Manager: CPU, memory, GPU, disk, network and battery. Measures once a
/// second only while the phone is looking at it, and stops 15 seconds after it stops asking.
/// </summary>
public static unsafe class Monitor
{
    const int HistoryLength = 60;
    static readonly object Gate = new();
    static readonly object SampleGate = new();
    static long _wantedAt = -100_000;
    static Thread? _thread;
    static readonly AutoResetEvent WakeUp = new(false);

    static double _cpu, _ramUsed, _ramTotal, _diskRead, _diskWrite, _diskActive, _netDown, _netUp;
    static GpuDto? _gpu;
    static readonly List<double> CpuH = new(), RamH = new(), GpuH = new(), DownH = new(), UpH = new(), DiskH = new();
    static long _pIdle, _pKernel, _pUser;
    static long _pNetRx = -1, _pNetTx = -1, _pNetAt;
    static IntPtr _pdh, _cRead, _cWrite, _cIdle;
    static string _cpuName = "";

    public static void Start()
    {
        _thread = new Thread(Loop) { IsBackground = true, Name = "monitor" };
        _thread.Start();
    }

    public static SystemDto Get()
    {
        bool first = Environment.TickCount64 - Interlocked.Read(ref _wantedAt) > 15000;
        Interlocked.Exchange(ref _wantedAt, Environment.TickCount64);
        if (first)
        {
            // Two quick readings now, so the first answer already has real numbers (CPU needs two).
            lock (SampleGate) { try { Sample(); Thread.Sleep(300); Sample(); } catch (Exception ex) { Log.Warn($"Measuring the PC failed: {ex.Message}"); } }
            WakeUp.Set();
        }
        lock (Gate)
        {
            Native.GetSystemPowerStatus(out var ps);
            bool hasBattery = ps.BatteryFlag != 128 && ps.BatteryFlag != 255;
            var battery = new BatteryDto(hasBattery, ps.BatteryLifePercent == 255 ? 0 : ps.BatteryLifePercent, ps.ACLineStatus == 1, (ps.BatteryFlag & 8) != 0);
            return new SystemDto(CpuName(), Math.Round(_cpu, 1), Environment.ProcessorCount, Math.Round(_ramUsed), Math.Round(_ramTotal), _gpu,
                _diskRead, _diskWrite, Math.Round(_diskActive, 1), _netDown, _netUp, battery, Environment.TickCount64,
                CpuH.ToList(), RamH.ToList(), GpuH.ToList(), DownH.ToList(), UpH.ToList(), DiskH.ToList(), Drives());
        }
    }

    static void Loop()
    {
        while (true)
        {
            if (Environment.TickCount64 - Interlocked.Read(ref _wantedAt) > 15000)
            {
                Close();
                WakeUp.WaitOne();
                continue;
            }
            lock (SampleGate) { try { Sample(); } catch (Exception ex) { Log.Warn($"Measuring the PC failed: {ex.Message}"); } }
            WakeUp.WaitOne(1000);
        }
    }

    static void Push(List<double> h, double v) { h.Add(Math.Round(v, 2)); if (h.Count > HistoryLength) h.RemoveAt(0); }

    static void Sample()
    {
        // CPU
        Native.GetSystemTimes(out var idle, out var kernel, out var user);
        double cpu = 0;
        if (_pKernel != 0)
        {
            long di = idle - _pIdle, dk = kernel - _pKernel, du = user - _pUser;
            long total = dk + du;
            if (total > 0) cpu = Math.Clamp((total - di) * 100.0 / total, 0, 100);
        }
        _pIdle = idle; _pKernel = kernel; _pUser = user;

        // Memory
        var m = new Native.MEMORYSTATUSEX { dwLength = (uint)sizeof(Native.MEMORYSTATUSEX) };
        Native.GlobalMemoryStatusEx(ref m);
        double ramTotal = m.ullTotalPhys / 1048576.0, ramUsed = (m.ullTotalPhys - m.ullAvailPhys) / 1048576.0;

        // Network (physical adapters that are up)
        long rx = 0, tx = 0;
        foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (ni.OperationalStatus != OperationalStatus.Up || ni.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
            if (IsVirtual(ni)) continue;
            try { var st = ni.GetIPStatistics(); rx += st.BytesReceived; tx += st.BytesSent; } catch { }
        }
        long now = Environment.TickCount64;
        double down = 0, up = 0;
        if (_pNetRx >= 0 && now > _pNetAt)
        {
            double sec = (now - _pNetAt) / 1000.0;
            down = Math.Max(0, (rx - _pNetRx) / sec);
            up = Math.Max(0, (tx - _pNetTx) / sec);
        }
        _pNetRx = rx; _pNetTx = tx; _pNetAt = now;

        // Disk
        double read = 0, write = 0, active = 0;
        if (_pdh == IntPtr.Zero && Native.PdhOpenQueryW(null, IntPtr.Zero, out _pdh) == 0)
        {
            Native.PdhAddEnglishCounterW(_pdh, @"\PhysicalDisk(_Total)\Disk Read Bytes/sec", IntPtr.Zero, out _cRead);
            Native.PdhAddEnglishCounterW(_pdh, @"\PhysicalDisk(_Total)\Disk Write Bytes/sec", IntPtr.Zero, out _cWrite);
            Native.PdhAddEnglishCounterW(_pdh, @"\PhysicalDisk(_Total)\% Idle Time", IntPtr.Zero, out _cIdle);
        }
        if (_pdh != IntPtr.Zero && Native.PdhCollectQueryData(_pdh) == 0)
        {
            read = Counter(_cRead);
            write = Counter(_cWrite);
            var idlePct = Counter(_cIdle);
            active = Math.Clamp(100 - idlePct, 0, 100);
        }

        var gpu = Gpu.Read();

        lock (Gate)
        {
            _cpu = cpu; _ramUsed = ramUsed; _ramTotal = ramTotal; _netDown = down; _netUp = up;
            _diskRead = read; _diskWrite = write; _diskActive = active; _gpu = gpu;
            Push(CpuH, cpu); Push(RamH, ramTotal > 0 ? ramUsed * 100 / ramTotal : 0); Push(GpuH, gpu?.Load ?? 0);
            Push(DownH, down); Push(UpH, up); Push(DiskH, active);
        }
    }

    static double Counter(IntPtr c)
    {
        if (c == IntPtr.Zero) return 0;
        return Native.PdhGetFormattedCounterValue(c, Native.PDH_FMT_DOUBLE | Native.PDH_FMT_NOCAP100, out _, out var v) == 0 ? v.DoubleValue : 0;
    }

    static void Close()
    {
        lock (Gate)
        {
            CpuH.Clear(); RamH.Clear(); GpuH.Clear(); DownH.Clear(); UpH.Clear(); DiskH.Clear();
            _pKernel = 0; _pNetRx = -1;
        }
    }

    public static bool IsVirtual(NetworkInterface ni)
    {
        var d = (ni.Description + " " + ni.Name).ToLowerInvariant();
        return d.Contains("virtual") || d.Contains("hyper-v") || d.Contains("tap-") || d.Contains("vpn") || d.Contains("bluetooth")
            || d.Contains("wsl") || d.Contains("loopback") || d.Contains("vethernet") || d.Contains("tailscale") || d.Contains("wireguard");
    }

    static string CpuName()
    {
        if (_cpuName.Length > 0) return _cpuName;
        var id = Environment.GetEnvironmentVariable("PROCESSOR_IDENTIFIER") ?? "";
        _cpuName = id.Contains("AMD", StringComparison.OrdinalIgnoreCase) ? "AMD processor" : id.Contains("Intel", StringComparison.OrdinalIgnoreCase) ? "Intel processor" : "Processor";
        try
        {
            // The marketing name lives in the registry; reading it needs no admin.
            using var key = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"HARDWARE\DESCRIPTION\System\CentralProcessor\0");
            if (key?.GetValue("ProcessorNameString") is string s && s.Trim().Length > 0) _cpuName = s.Trim();
        }
        catch { }
        return _cpuName;
    }

    public static List<DriveDto> Drives()
    {
        var list = new List<DriveDto>();
        foreach (var d in DriveInfo.GetDrives())
        {
            try
            {
                if (d.DriveType is not (DriveType.Fixed or DriveType.Removable or DriveType.Network)) continue;
                bool ready = d.IsReady;
                list.Add(new DriveDto(d.Name.TrimEnd('\\'), d.RootDirectory.FullName, ready ? d.VolumeLabel : "",
                    ready ? d.AvailableFreeSpace : 0, ready ? d.TotalSize : 0, d.DriveType.ToString().ToLowerInvariant(), ready));
            }
            catch { }
        }
        return list;
    }
}

/// <summary>NVIDIA GPU load, memory and temperature through the driver's own library (nvml.dll).</summary>
public static unsafe class Gpu
{
    [StructLayout(LayoutKind.Sequential)] struct Util { public uint gpu, memory; }
    [StructLayout(LayoutKind.Sequential)] struct Mem { public ulong total, free, used; }

    static bool _tried, _ok;
    static IntPtr _dev;
    static string _name = "";
    static delegate* unmanaged<IntPtr, Util*, int> _util;
    static delegate* unmanaged<IntPtr, Mem*, int> _mem;
    static delegate* unmanaged<IntPtr, int, uint*, int> _temp;

    public static GpuDto? Read()
    {
        if (!_tried) Init();
        if (!_ok) return null;
        Util u; Mem m; uint t = 0;
        if (_util(_dev, &u) != 0) return null;
        _mem(_dev, &m);
        _temp(_dev, 0, &t);
        return new GpuDto(_name, u.gpu, m.used / 1048576.0, m.total / 1048576.0, t);
    }

    static void Init()
    {
        _tried = true;
        try
        {
            var path = Path.Combine(Environment.SystemDirectory, "nvml.dll");
            if (!NativeLibrary.TryLoad(path, out var lib) && !NativeLibrary.TryLoad("nvml.dll", out lib)) return;
            var init = (delegate* unmanaged<int>)NativeLibrary.GetExport(lib, "nvmlInit_v2");
            if (init() != 0) return;
            var byIndex = (delegate* unmanaged<uint, IntPtr*, int>)NativeLibrary.GetExport(lib, "nvmlDeviceGetHandleByIndex_v2");
            IntPtr dev;
            if (byIndex(0, &dev) != 0) return;
            _dev = dev;
            var getName = (delegate* unmanaged<IntPtr, byte*, uint, int>)NativeLibrary.GetExport(lib, "nvmlDeviceGetName");
            byte* buf = stackalloc byte[96];
            if (getName(dev, buf, 96) == 0) _name = new string((sbyte*)buf).Replace("NVIDIA ", "").Trim();
            _util = (delegate* unmanaged<IntPtr, Util*, int>)NativeLibrary.GetExport(lib, "nvmlDeviceGetUtilizationRates");
            _mem = (delegate* unmanaged<IntPtr, Mem*, int>)NativeLibrary.GetExport(lib, "nvmlDeviceGetMemoryInfo");
            _temp = (delegate* unmanaged<IntPtr, int, uint*, int>)NativeLibrary.GetExport(lib, "nvmlDeviceGetTemperature");
            _ok = true;
            Log.Info($"GPU found: {_name}.");
        }
        catch (Exception ex) { Log.Info($"No NVIDIA GPU readings ({ex.Message})."); }
    }
}
