// Network side of the DMX module: sends Art-Net or sACN (E1.31) to an Ethernet-to-DMX node.
// Compiled by init.ps1 with Add-Type. Everything is static, so every Pode runspace (routes,
// timer) sees the same engine. One background thread sends; nothing here blocks a web request.
//
// Outputs are numbered 1-8 (the DMX ports). Output n is sent as universe StartUniverse + n - 1.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Threading;

public class WzDmxNode
{
    public string Ip;
    public string Name;
    public int[] Universes;      // Art-Net universes its DMX outputs listen to
    public DateTime LastSeen;    // UTC
}

public static class WzDmxEngine
{
    public const int Outputs = 8;
    const int ArtNetPort = 6454;
    const int SacnPort = 5568;
    const int FrameMs = 25;          // 40 frames a second while something changes
    const int IdleMs = 200;          // repeat an unchanged look, so a node never times out
    const int PollMs = 3000;

    static readonly object Gate = new object();
    static readonly Stopwatch Clock = Stopwatch.StartNew();

    // Every array is [output][slot], zero based
    static readonly byte[][] From = Make<byte>();
    static readonly byte[][] Target = Make<byte>();
    static readonly long[][] FadeStart = Make<long>();
    static readonly int[][] FadeLength = Make<int>();
    static readonly bool[][] Light = Make<bool>();   // slots that master and blackout act on
    static readonly bool[] Used = new bool[Outputs];
    static readonly byte[] Sequence = new byte[Outputs];

    static readonly Dictionary<string, WzDmxNode> Found = new Dictionary<string, WzDmxNode>();

    static bool _enabled;
    static string _protocol = "artnet";
    static IPAddress _address;
    static int _startUniverse;
    static byte _priority = 100;
    static byte[] _cid = new byte[16];
    static double _master = 1;
    static bool _blackout;
    static string _error = "";
    static bool _findNow;
    static bool _changed;
    static Socket _socket;
    static Thread _thread;
    static volatile bool _run;

    static T[][] Make<T>()
    {
        var a = new T[Outputs][];
        for (int i = 0; i < Outputs; i++) { a[i] = new T[512]; }
        return a;
    }

    // address: IPv4 as text. Blank is allowed for sACN only and means multicast.
    public static void Configure(bool enabled, string protocol, string address, int startUniverse, int priority, string cid)
    {
        lock (Gate)
        {
            _enabled = enabled;
            _protocol = protocol == "sacn" ? "sacn" : "artnet";
            _address = string.IsNullOrEmpty(address) ? null : IPAddress.Parse(address);
            _startUniverse = startUniverse;
            _priority = (byte)priority;
            _cid = new Guid(cid).ToByteArray();
            _error = "";
            _changed = true;
        }
    }

    public static void Start()
    {
        lock (Gate)
        {
            if (_thread != null && _thread.IsAlive && _run) { return; }
            _run = true;
            _changed = true;
            _thread = new Thread(Loop) { IsBackground = true, Name = "WZ DMX" };
            _thread.Start();
        }
    }

    // Levels are kept, so a reload in place carries on with the same look.
    public static void Stop()
    {
        Thread t;
        lock (Gate) { _run = false; t = _thread; _thread = null; }
        if (t != null) { t.Join(2000); }
    }

    // Which outputs have fixtures, and which slots are light (slots: output * 512 + slot, zero based).
    // Slots outside "patched" go to 0, so a removed fixture does not stay lit.
    public static void SetPatch(int[] patched, int[] light)
    {
        lock (Gate)
        {
            var keep = new HashSet<int>(patched);
            for (int o = 0; o < Outputs; o++)
            {
                bool any = false;
                for (int s = 0; s < 512; s++)
                {
                    Light[o][s] = false;
                    if (keep.Contains(o * 512 + s)) { any = true; }
                    else { Target[o][s] = 0; From[o][s] = 0; FadeLength[o][s] = 0; }
                }
                // an output that lost its last fixture stays on air at 0; otherwise the node holds the old look
                Used[o] = Used[o] || any;
            }
            foreach (int i in light) { Light[i / 512][i % 512] = true; }
            _changed = true;
        }
    }

    public static void SetLevels(int output, int firstSlot, byte[] levels, int fadeMs)
    {
        lock (Gate)
        {
            long now = Clock.ElapsedMilliseconds;
            for (int i = 0; i < levels.Length && firstSlot + i < 512; i++)
            {
                int s = firstSlot + i;
                From[output][s] = Current(output, s, now);
                Target[output][s] = levels[i];
                FadeStart[output][s] = now;
                FadeLength[output][s] = fadeMs;
            }
            _changed = true;
        }
    }

    // Where the levels are going, before master and blackout.
    public static byte[] GetLevels(int output, int firstSlot, int count)
    {
        var r = new byte[count];
        lock (Gate) { Array.Copy(Target[output], firstSlot, r, 0, count); }
        return r;
    }

    public static double Master
    {
        get { lock (Gate) { return _master; } }
        set { lock (Gate) { _master = Math.Max(0, Math.Min(1, value)); _changed = true; } }
    }

    public static bool Blackout
    {
        get { lock (Gate) { return _blackout; } }
        set { lock (Gate) { _blackout = value; _changed = true; } }
    }

    public static string Error { get { lock (Gate) { return _error; } } }

    // Asks every Art-Net node on the network to answer. Works while output is off too.
    public static void Find() { lock (Gate) { _findNow = true; } }

    // Nodes that answered in the last minute.
    public static WzDmxNode[] Nodes()
    {
        lock (Gate)
        {
            var list = new List<WzDmxNode>();
            foreach (var n in Found.Values)
            {
                if ((DateTime.UtcNow - n.LastSeen).TotalSeconds < 60) { list.Add(n); }
            }
            return list.ToArray();
        }
    }

    static byte Current(int o, int s, long now)
    {
        int len = FadeLength[o][s];
        long t = now - FadeStart[o][s];
        if (len <= 0 || t >= len) { return Target[o][s]; }
        return (byte)Math.Round(From[o][s] + (Target[o][s] - From[o][s]) * (t / (double)len));
    }

    static void Loop()
    {
        var me = Thread.CurrentThread;
        var last = Make<byte>();
        long lastSend = -IdleMs, lastPoll = -PollMs;
        var buffer = new byte[2048];
        while (_run && me == _thread)
        {
            long began = Clock.ElapsedMilliseconds;
            try
            {
                if (_socket == null) { _socket = Open(); }

                bool enabled, find, force, artnet;
                IPAddress address;
                lock (Gate)
                {
                    enabled = _enabled; find = _findNow; _findNow = false;
                    force = _changed; _changed = false;
                    address = _address; artnet = _protocol == "artnet";
                }

                if (find) { foreach (var b in Broadcasts()) { try { SendPoll(b); } catch (SocketException) { } } }
                if (enabled && address != null && began - lastPoll >= PollMs)
                {
                    lastPoll = began;
                    SendPoll(address);
                }
                Receive(buffer);

                if (enabled && (!artnet || address != null))
                {
                    var packets = Render(last, began, force || began - lastSend >= IdleMs);
                    if (packets.Count > 0)
                    {
                        lastSend = began;
                        foreach (var p in packets) { _socket.SendTo(p.Value, p.Key); }
                    }
                }
                lock (Gate) { _error = ""; }
            }
            catch (Exception e)
            {
                lock (Gate) { _error = e.Message; _changed = true; }
                Close();
                Wait(me, 1000);
            }
            Thread.Sleep((int)Math.Max(1, FrameMs - (Clock.ElapsedMilliseconds - began)));
        }
        Close();
    }

    static void Wait(Thread me, int ms)
    {
        for (int i = 0; i < ms / 50 && _run && me == _thread; i++) { Thread.Sleep(50); }
    }

    static Socket Open()
    {
        var s = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
        s.EnableBroadcast = true;
        s.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.MulticastTimeToLive, 4);
        s.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
        // Nodes send their poll answers to port 6454, whichever port asked. If another program
        // holds that port, sending still works; only the node check does not.
        try { s.Bind(new IPEndPoint(IPAddress.Any, ArtNetPort)); }
        catch (SocketException) { s.Bind(new IPEndPoint(IPAddress.Any, 0)); }
        return s;
    }

    static void Close()
    {
        if (_socket != null) { try { _socket.Dispose(); } catch { } _socket = null; }
    }

    // Packets to send now, if any level moved or a repeat is due.
    static List<KeyValuePair<IPEndPoint, byte[]>> Render(byte[][] last, long now, bool repeat)
    {
        var list = new List<KeyValuePair<IPEndPoint, byte[]>>();
        lock (Gate)
        {
            for (int o = 0; o < Outputs; o++)
            {
                if (!Used[o]) { continue; }
                bool moved = false;
                for (int s = 0; s < 512; s++)
                {
                    byte v = Current(o, s, now);
                    if (Light[o][s]) { v = _blackout ? (byte)0 : (byte)Math.Round(v * _master); }
                    if (last[o][s] != v) { last[o][s] = v; moved = true; }
                }
                if (!moved && !repeat) { continue; }
                int universe = _startUniverse + o;
                Sequence[o]++;
                if (_protocol == "sacn")
                {
                    var to = _address ?? new IPAddress(new byte[] { 239, 255, (byte)(universe >> 8), (byte)universe });
                    list.Add(new KeyValuePair<IPEndPoint, byte[]>(new IPEndPoint(to, SacnPort), Sacn(universe, Sequence[o], last[o])));
                }
                else if (_address != null)
                {
                    if (Sequence[o] == 0) { Sequence[o] = 1; }   // 0 means "no sequence" in Art-Net
                    list.Add(new KeyValuePair<IPEndPoint, byte[]>(new IPEndPoint(_address, ArtNetPort), ArtDmx(universe, Sequence[o], last[o])));
                }
            }
        }
        return list;
    }

    static byte[] ArtHeader(int length, int opCode)
    {
        var p = new byte[length];
        Encoding.ASCII.GetBytes("Art-Net").CopyTo(p, 0);
        p[8] = (byte)opCode; p[9] = (byte)(opCode >> 8);
        p[11] = 14;                                            // protocol version
        return p;
    }

    static byte[] ArtDmx(int universe, byte sequence, byte[] levels)
    {
        var p = ArtHeader(18 + 512, 0x5000);
        p[12] = sequence;
        p[14] = (byte)universe;                                // sub-net and universe
        p[15] = (byte)((universe >> 8) & 0x7F);                // net
        p[16] = 2;                                             // 512, high byte first
        levels.CopyTo(p, 18);
        return p;
    }

    static void SendPoll(IPAddress to)
    {
        _socket.SendTo(ArtHeader(14, 0x2000), new IPEndPoint(to, ArtNetPort));
    }

    // 255.255.255.255 leaves by one network only, so add the broadcast address of each network.
    static List<IPAddress> Broadcasts()
    {
        var list = new List<IPAddress> { IPAddress.Broadcast };
        foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (nic.OperationalStatus == OperationalStatus.Down || nic.NetworkInterfaceType == NetworkInterfaceType.Loopback) { continue; }
            foreach (var a in nic.GetIPProperties().UnicastAddresses)
            {
                if (a.Address.AddressFamily != AddressFamily.InterNetwork || a.IPv4Mask == null) { continue; }
                byte[] ip = a.Address.GetAddressBytes(), mask = a.IPv4Mask.GetAddressBytes();
                for (int i = 0; i < 4; i++) { ip[i] |= (byte)~mask[i]; }
                list.Add(new IPAddress(ip));
            }
        }
        return list;
    }

    static void Put16(byte[] p, int at, int v) { p[at] = (byte)(v >> 8); p[at + 1] = (byte)v; }

    // ANSI E1.31 data packet
    static byte[] Sacn(int universe, byte sequence, byte[] levels)
    {
        var p = new byte[638];
        Put16(p, 0, 0x0010);
        Encoding.ASCII.GetBytes("ASC-E1.17").CopyTo(p, 4);
        Put16(p, 16, 0x7000 | (638 - 16));
        p[21] = 4;                                             // VECTOR_ROOT_E131_DATA
        _cid.CopyTo(p, 22);
        Put16(p, 38, 0x7000 | (638 - 38));
        p[43] = 2;                                             // VECTOR_E131_DATA_PACKET
        Encoding.ASCII.GetBytes("WZ Management").CopyTo(p, 44);
        p[108] = _priority;
        p[111] = sequence;
        Put16(p, 113, universe);
        Put16(p, 115, 0x7000 | (638 - 115));
        p[117] = 2;                                            // VECTOR_DMP_SET_PROPERTY
        p[118] = 0xA1;
        Put16(p, 121, 1);
        Put16(p, 123, 513);                                    // start code + 512 slots
        levels.CopyTo(p, 126);
        return p;
    }

    static void Receive(byte[] buffer)
    {
        for (int i = 0; i < 200 && _socket.Available > 0; i++)
        {
            EndPoint from = new IPEndPoint(IPAddress.Any, 0);
            int n;
            try { n = _socket.ReceiveFrom(buffer, ref from); }
            catch (SocketException) { continue; }              // Windows reports "port closed" here
            if (n < 194 || Encoding.ASCII.GetString(buffer, 0, 7) != "Art-Net") { continue; }
            if (buffer[8] != 0x00 || buffer[9] != 0x21) { continue; }   // ArtPollReply only

            var universes = new List<int>();
            for (int port = 0; port < 4; port++)
            {
                if ((buffer[174 + port] & 0x80) != 0)
                {
                    universes.Add((buffer[18] & 0x7F) << 8 | (buffer[19] & 0x0F) << 4 | (buffer[190 + port] & 0x0F));
                }
            }
            string ip = ((IPEndPoint)from).Address.ToString();
            string name = Text(buffer, 44, 64);
            if (name == "") { name = Text(buffer, 26, 18); }
            lock (Gate)
            {
                WzDmxNode node;
                // a node with more than 4 ports answers once per group of ports
                if (Found.TryGetValue(ip, out node) && (DateTime.UtcNow - node.LastSeen).TotalSeconds < 1)
                {
                    foreach (int u in node.Universes) { if (!universes.Contains(u)) { universes.Add(u); } }
                    universes.Sort();
                }
                else if (Found.Count >= 200 && !Found.ContainsKey(ip)) { Found.Clear(); }
                Found[ip] = new WzDmxNode { Ip = ip, Name = name, Universes = universes.ToArray(), LastSeen = DateTime.UtcNow };
            }
        }
    }

    static string Text(byte[] b, int at, int max)
    {
        int n = 0;
        while (n < max && b[at + n] != 0) { n++; }
        return Encoding.ASCII.GetString(b, at, n).Trim();
    }
}
