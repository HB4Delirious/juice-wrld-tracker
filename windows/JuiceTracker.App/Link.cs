using System.IO;
using System.Net.Sockets;
using System.Text.Json.Nodes;
using System.Windows;
using Windows.Devices.Enumeration;
using Windows.Networking;
using Windows.Networking.ServiceDiscovery.Dnssd;
using Windows.Networking.Sockets;

namespace JuiceTracker.App;

/// Link and sync (docs/link.md): finds Juice Tracker on your other devices with Bonjour (Windows' DNS-SD), and keeps
/// the sync document (sync.json): one entry per wish, note, rating, tier list, game save and trivia best, stamped with
/// when and where it last changed. The conversation itself (hello, sync) is LinkNode in the engine.
static class Link
{
    const string Service = "_juicetracker._tcp";
    static string DocFile => Path.Combine(Store.DataDir, "sync.json");
    public static string DeviceId { get; private set; } = "";
    public static string Status { get; private set; } = "";
    public static DateTime? LastSync => node?.LastSync;
    /// Devices seen or connected changed, or a sync went out or came in (always raised on the UI thread).
    public static event Action? Changed;

    // MARK: The sync document

    static readonly object gate = new();
    static JsonObject entries = [];
    static bool loaded;
    static Timer? soon;

    /// The games' saved strings, with what each one is when there's nothing in it.
    static readonly (string Key, Func<Store.Personal, string> Get, Action<Store.Personal, string> Set, string Blank)[] GameKeys =
    [
        ("heardleSaved", m => m.HeardleSaved, (m, s) => m.HeardleSaved = s, ""), ("heardleStats", m => m.HeardleStats, (m, s) => m.HeardleStats = s, "0,0,0,0"),
        ("heardleCounted", m => m.HeardleCounted, (m, s) => m.HeardleCounted = s, ""), ("wordleSaved", m => m.WordleSaved, (m, s) => m.WordleSaved = s, ""),
        ("wordleStats", m => m.WordleStats, (m, s) => m.WordleStats = s, "0,0,0,0"), ("wordleCounted", m => m.WordleCounted, (m, s) => m.WordleCounted = s, ""),
    ];
    static bool Mine(string key) => key == "wishOrder" || GameKeys.Any(g => key == "game/" + g.Key)
        || key.StartsWith("wish/") || key.StartsWith("note/") || key.StartsWith("rating/") || key.StartsWith("tierList/") || key.StartsWith("trivia/");
    // nothing in it: not sent, so a new device's empty games and lists never beat real ones
    static bool Blank(JsonNode? v) => v is null || v.ToJsonString() is "\"\"" or "\"0,0,0,0\"" or "[]";
    static bool Deleted(JsonNode? e) => e?["del"] is JsonValue d && d.TryGetValue<bool>(out var b) && b;
    static long Now => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

    /// This device's data as sync entries' values, by key.
    static Dictionary<string, JsonNode> View(Store.Personal me)
    {
        var v = new Dictionary<string, JsonNode>();
        foreach (var (id, at) in me.Wish) v["wish/" + id] = at;
        v["wishOrder"] = new JsonArray([.. me.WishOrder.Select(id => (JsonNode)id)]);
        foreach (var (id, text) in me.Notes) v["note/" + id] = text;
        foreach (var (id, r) in me.Ratings) v["rating/" + id] = r;
        foreach (var l in me.TierLists)
            v["tierList/" + l.Id] = new JsonObject { ["id"] = l.Id, ["name"] = l.Name, ["era"] = l.Era, ["rows"] = new JsonArray([.. l.Rows.Select(r => (JsonNode)new JsonArray([.. r.Select(id => (JsonNode)id)]))]) };
        foreach (var g in GameKeys) v["game/" + g.Key] = g.Get(me);
        foreach (var (k, best) in me.Trivia) v["trivia/" + k] = best;
        return v.Where(kv => !Blank(kv.Value)).ToDictionary();
    }

    /// Reads the document and this device's id (made once), then catches up on changes made while the app was closed.
    /// Called once the saved data is read.
    public static void Load()
    {
        var idFile = Path.Combine(Store.DataDir, "device-id.txt");
        try { DeviceId = File.Exists(idFile) ? File.ReadAllText(idFile).Trim() : ""; } catch (IOException) { }
        if (DeviceId.Length == 0) { DeviceId = Guid.NewGuid().ToString().ToUpperInvariant(); try { File.WriteAllText(idFile, DeviceId); } catch (IOException) { } }
        bool first = !File.Exists(DocFile);
        try { entries = first ? [] : JsonNode.Parse(File.ReadAllText(DocFile)) as JsonObject ?? []; }
        catch (Exception e) when (e is IOException or System.Text.Json.JsonException) { entries = []; }
        loaded = true;
        // the first time, what's already here is stamped as old (t = 0), so it never beats another device's edits
        Stamp(Store.Shared.Me, first ? 0 : Now);
        if (Store.Shared.Me.SyncOn) _ = StartAsync();
    }

    /// Called whenever personal.json is saved: every entry whose value changed (or went away) gets a new stamp, and
    /// 2 seconds after the last change the document goes to every device.
    public static void Stamp(Store.Personal me, long? at = null)
    {
        if (!loaded) return;
        var view = View(me); long t = at ?? Now; bool any = false;
        lock (gate)
        {
            foreach (var (k, value) in view)
                if (entries[k] is not JsonObject e || Deleted(e) || !JsonNode.DeepEquals(e["v"], value)) { entries[k] = new JsonObject { ["t"] = Engine.SyncStampTime(entries[k], t), ["d"] = DeviceId, ["v"] = value }; any = true; }
            foreach (var k in entries.Select(kv => kv.Key).Where(k => Mine(k) && !view.ContainsKey(k)).ToList())
                if (!Deleted(entries[k]) && !Blank(entries[k]?["v"])) { entries[k] = new JsonObject { ["t"] = Engine.SyncStampTime(entries[k], t), ["d"] = DeviceId, ["del"] = true }; any = true; }
        }
        if (any) Soon();
    }

    static void Soon() { soon ??= new Timer(_ => Flush()); soon.Change(2000, Timeout.Infinite); }
    static void Flush()
    {
        string text; lock (gate) text = entries.ToJsonString();
        try { var tmp = DocFile + ".tmp"; File.WriteAllText(tmp, text); File.Move(tmp, DocFile, true); } catch (IOException) { }
        if (node is { } n) _ = n.SendSyncAsync();
    }

    /// Another device's entries: merged, and the ones it won put into this device's data (UI thread).
    static void Merge(JsonObject remote)
    {
        List<string> changed;
        lock (gate) (entries, changed) = Engine.SyncMerge(entries, remote);
        if (changed.Count == 0) return;
        var me = Store.Shared.Me;
        foreach (var k in changed.Where(Mine)) Apply(me, k, entries[k]);
        Soon(); // saves the document, and passes the news on to devices that didn't hear it
        if (changed.Any(Mine)) Store.Shared.SavePersonal(); // refreshes the open page; its Stamp finds nothing new
    }

    static void Apply(Store.Personal me, string key, JsonNode? e)
    {
        var v = Deleted(e) ? null : e?["v"];
        static string? Str(JsonNode? n) => n is JsonValue x && x.TryGetValue<string>(out var s) ? s : null;
        int? num = v is JsonValue nv && nv.GetValueKind() == System.Text.Json.JsonValueKind.Number
            && double.TryParse(nv.ToJsonString(), System.Globalization.CultureInfo.InvariantCulture, out var d) ? (int)d : null;
        var slash = key.IndexOf('/'); var (kind, id) = slash < 0 ? (key, "") : (key[..slash], key[(slash + 1)..]);
        switch (kind)
        {
            case "wish": if (Str(v) is { } at) me.Wish[id] = at; else me.Wish.Remove(id); break;
            case "note": if (Str(v) is { Length: > 0 } text) me.Notes[id] = text; else me.Notes.Remove(id); break;
            case "rating": if (num is > 0) me.Ratings[id] = Math.Min(num.Value, 5); else me.Ratings.Remove(id); break;
            case "trivia": if (num is { } best) me.Trivia[id] = best; else me.Trivia.Remove(id); break;
            case "wishOrder": me.WishOrder = v is JsonArray order ? [.. order.Select(Str).OfType<string>()] : []; break;
            case "game": if (GameKeys.FirstOrDefault(g => g.Key == id) is { Key: not null } game) game.Set(me, Str(v) ?? game.Blank); break;
            case "tierList":
                var n = me.TierLists.FindIndex(l => l.Id == id);
                if (v is not JsonObject o) { if (n >= 0) me.TierLists.RemoveAt(n); break; }
                var list = new TierList
                {
                    Id = id, Name = Str(o["name"]) ?? "My tier list", Era = Str(o["era"]) ?? "",
                    Rows = [.. Enumerable.Range(0, 5).Select(r => (o["rows"] as JsonArray)?.ElementAtOrDefault(r) is JsonArray row ? row.Select(Str).OfType<string>().ToList() : [])],
                };
                if (n >= 0) me.TierLists[n] = list; else me.TierLists.Add(list);
                break;
        }
    }

    // MARK: Finding devices and talking to them

    static LinkNode? node;
    static StreamSocketListener? listener;
    static DeviceWatcher? watcher;
    static Timer? retry;
    static CancellationTokenSource stop = new();
    static readonly Dictionary<string, DeviceInformation> found = [];   // Bonjour results, by Windows' id for them
    static readonly Dictionary<string, string> seen = [];               // device id → name, for devices found right now
    static readonly HashSet<string> connecting = [];                    // device ids with a connection we opened

    /// Devices on the network right now, and whether they're connected.
    public static List<(string Name, bool Connected)> Devices
    {
        get
        {
            if (node is null) return [];
            var peers = node.Peers; List<(string, bool)> list;
            lock (found) list = [.. seen.Where(kv => !peers.Any(p => p.Id == kv.Key)).Select(kv => (kv.Value, false))];
            return [.. peers.Select(p => (p.Name.Length > 0 ? p.Name : p.Kind, true)), .. list];
        }
    }

    static void Ui(Action a) => Application.Current?.Dispatcher.BeginInvoke(a);

    public static async Task StartAsync()
    {
        if (node is not null) return;
        var name = Environment.MachineName;
        node = new LinkNode(DeviceId, "windows", name)
        {
            Document = () => { lock (gate) return (JsonObject)entries.DeepClone(); },
            Received = (_, e) => Ui(() => Merge(e)),
        };
        node.Changed += () => Ui(() => Changed?.Invoke());
        stop = new CancellationTokenSource();
        try
        {
            // Windows Firewall may ask about this the first time
            listener = new StreamSocketListener();
            listener.ConnectionReceived += (s, a) => _ = ServeAsync(a.Socket);
            await listener.BindServiceNameAsync("");
            var service = new DnssdServiceInstance($"{name.Replace('.', '-')}.{Service}.local", new HostName(name + ".local"), ushort.Parse(listener.Information.LocalPort));
            service.TextAttributes["id"] = DeviceId; service.TextAttributes["kind"] = "windows"; service.TextAttributes["v"] = $"{LinkNode.Version}";
            var r = await service.RegisterStreamSocketListenerAsync(listener);
            Status = r.Status == DnssdRegistrationStatus.Success ? "" : $"Other devices may not see this PC ({r.Status}).";

            watcher = DeviceInformation.CreateWatcher(
                $"System.Devices.AepService.ProtocolId:=\"{{4526e8c1-8aac-4153-9b16-55e86ada0e54}}\" AND System.Devices.Dnssd.Domain:=\"local\" AND System.Devices.Dnssd.ServiceName:=\"{Service}\"",
                ["System.Devices.Dnssd.TextAttributes", "System.Devices.Dnssd.PortNumber", "System.Devices.IpAddress", "System.Devices.Dnssd.HostName"],
                DeviceInformationKind.AssociationEndpointService);
            watcher.Added += (_, d) => { lock (found) found[d.Id] = d; Seen(d); };
            watcher.Updated += (_, u) => { DeviceInformation? d; lock (found) if (found.TryGetValue(u.Id, out d)) d.Update(u); if (d is not null) Seen(d); };
            watcher.Removed += (_, u) => { lock (found) { if (found.Remove(u.Id, out var d) && Txt(d, "id") is { } id) seen.Remove(id); } Ui(() => Changed?.Invoke()); };
            watcher.Start();
            // a dropped connection to a device that's still there is opened again
            retry = new Timer(_ => { List<DeviceInformation> all; lock (found) all = [.. found.Values]; all.ForEach(Seen); }, null, 30_000, 30_000);
        }
        catch (Exception e) { Status = $"Sync couldn't start: {e.Message}"; Stop(); return; }
        Ui(() => Changed?.Invoke());
    }

    public static void Stop()
    {
        stop.Cancel();
        retry?.Dispose(); retry = null;
        if (watcher is { Status: DeviceWatcherStatus.Started or DeviceWatcherStatus.EnumerationCompleted }) watcher.Stop();
        watcher = null;
        listener?.Dispose(); listener = null; // ends the Bonjour registration too
        node = null;
        lock (found) { found.Clear(); seen.Clear(); }
        Ui(() => Changed?.Invoke());
    }

    static string? Txt(DeviceInformation d, string key) =>
        d.Properties.TryGetValue("System.Devices.Dnssd.TextAttributes", out var t) && t is string[] txt ? txt.FirstOrDefault(x => x.StartsWith(key + "="))?[(key.Length + 1)..] : null;

    /// A device found (or found again): remembered for Settings, and connected to if its id sorts higher than ours.
    static void Seen(DeviceInformation d)
    {
        if (node is not { } n || Txt(d, "id") is not { Length: > 0 } id || id == DeviceId || Txt(d, "v") != $"{LinkNode.Version}") return;
        lock (found) seen[id] = d.Name;
        Ui(() => Changed?.Invoke());
        if (string.CompareOrdinal(DeviceId, id) >= 0 || n.IsConnected(id)) return; // the other side connects to us
        var hosts = d.Properties.TryGetValue("System.Devices.IpAddress", out var a) && a is string[] ips ? ips.OrderBy(ip => ip.Contains(':')).ToList() : [];
        if (!d.Properties.TryGetValue("System.Devices.Dnssd.PortNumber", out var p) || p is null) return;
        _ = ConnectAsync(n, id, hosts, Convert.ToInt32(p));
    }

    static async Task ConnectAsync(LinkNode n, string id, List<string> hosts, int port)
    {
        lock (connecting) if (!connecting.Add(id)) return;
        try
        {
            foreach (var host in hosts)
            {
                using var client = new TcpClient();
                try { await client.ConnectAsync(host, port, stop.Token).AsTask().WaitAsync(TimeSpan.FromSeconds(5)); }
                catch (Exception e) when (e is SocketException or TimeoutException or OperationCanceledException) { continue; }
                using var closer = stop.Token.Register(client.Dispose);
                var s = client.GetStream();
                await n.RunAsync(s, s, stop.Token);
                return;
            }
        }
        finally { lock (connecting) connecting.Remove(id); }
    }

    static async Task ServeAsync(StreamSocket socket)
    {
        using (socket)
        using (stop.Token.Register(socket.Dispose))
            if (node is { } n) await n.RunAsync(socket.InputStream.AsStreamForRead(), socket.OutputStream.AsStreamForWrite(), stop.Token);
    }
}
