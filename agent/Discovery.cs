using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;

namespace Tether.Agent;

/// <summary>
/// Lets the phone find this PC on the home network: the phone shouts "TETHER?" on UDP port 47820
/// and the helper answers with its name and port. Nothing else is said over UDP.
/// </summary>
public static class Discovery
{
    public const int Port = 47820;
    static UdpClient? _udp;

    public static void Start()
    {
        try
        {
            _udp = new UdpClient(AddressFamily.InterNetwork);
            _udp.Client.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
            _udp.Client.Bind(new IPEndPoint(IPAddress.Any, Port));
            _ = Task.Run(Loop);
        }
        catch (Exception ex) { Log.Warn($"The phone won't be able to find this PC by itself (UDP {Port}: {ex.Message}). It can still connect by IP address."); }
    }

    static async Task Loop()
    {
        while (_udp != null)
        {
            try
            {
                var r = await _udp.ReceiveAsync();
                if (Encoding.UTF8.GetString(r.Buffer).Trim() != "TETHER?") continue;
                var hello = JsonSerializer.Serialize(Server.Hello(), J.Default.HelloDto);
                var bytes = Encoding.UTF8.GetBytes(hello);
                await _udp.SendAsync(bytes, bytes.Length, r.RemoteEndPoint);
            }
            catch (ObjectDisposedException) { return; }
            catch (Exception ex) { Log.Warn($"Discovery: {ex.Message}"); await Task.Delay(1000); }
        }
    }

    public static void Stop() { try { _udp?.Dispose(); } catch { } _udp = null; }

    /// <summary>Network card addresses for Wake-on-LAN: wired first, then Wi-Fi.</summary>
    public static List<string> Macs()
    {
        var list = new List<(int Rank, string Mac)>();
        foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (ni.NetworkInterfaceType is not (NetworkInterfaceType.Ethernet or NetworkInterfaceType.GigabitEthernet or NetworkInterfaceType.Wireless80211 or NetworkInterfaceType.FastEthernetT)) continue;
            if (Monitor.IsVirtual(ni)) continue;
            var bytes = ni.GetPhysicalAddress().GetAddressBytes();
            if (bytes.Length != 6 || bytes.All(b => b == 0)) continue;
            int rank = ni.NetworkInterfaceType == NetworkInterfaceType.Wireless80211 ? 2 : 1;
            list.Add((rank, string.Join(":", bytes.Select(b => b.ToString("X2")))));
        }
        return list.OrderBy(x => x.Rank).Select(x => x.Mac).Distinct().ToList();
    }
}
