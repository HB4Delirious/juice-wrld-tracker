using System.Text;
using System.Text.Json.Nodes;

namespace JuiceTracker;

// Link (docs/link.md): the sync merge rule, and one device's end of the conversation (hello, then sync). Finding
// devices (Bonjour) is the app's job; this part is plain streams, so its tests run on any OS.

public static partial class Engine
{
    /// Merges another device's sync entries into ours: per key the newer entry wins (larger `t`, then larger device id
    /// `d`, compared ordinal; a tie on both keeps ours). Returns the merged entries and, sorted, the keys the other side
    /// won: the ones to apply to this device's data. The Mac's Engine.syncMerge.
    public static (JsonObject Entries, List<string> Changed) SyncMerge(JsonObject local, JsonObject remote)
    {
        var output = (JsonObject)local.DeepClone(); var changed = new List<string>();
        foreach (var (key, theirs) in remote)
        {
            if (theirs is not JsonObject) continue;
            if (local[key] is JsonObject ours && !SyncNewer(theirs, ours)) continue;
            output[key] = theirs.DeepClone();
            changed.Add(key);
        }
        changed.Sort(StringComparer.Ordinal);
        return (output, changed);
    }

    static bool SyncNewer(JsonNode a, JsonNode b)
    {
        string D(JsonNode n) => n["d"] is JsonValue v && v.TryGetValue<string>(out var d) ? d : "";
        return SyncT(a) != SyncT(b) ? SyncT(a) > SyncT(b) : string.CompareOrdinal(D(a), D(b)) > 0;
    }

    /// An entry's time: a whole number in 0..2^53 (read the same by both engines); anything else counts as 0. Via the
    /// text: a number made in memory (a long) won't TryGetValue as anything but its own type.
    /// The time to stamp an edit with: now, but later than the entry it replaces, whatever this clock says (Swift's syncStamp).
    public static long SyncStampTime(JsonNode? old, long now) => old is null ? now : Math.Max(now, SyncT(old) + 1);

    public static long SyncT(JsonNode? n) => n?["t"] is JsonValue v && v.GetValueKind() == System.Text.Json.JsonValueKind.Number
        && double.TryParse(v.ToJsonString(), System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var t)
        && t >= 0 && t <= 9007199254740992 && t == Math.Floor(t) ? (long)t : 0;
}

/// A device on the other end of a Link connection, once it said hello.
public sealed class LinkPeer(string id, string kind, string name, Stream output)
{
    /// Ends this connection (the device connected again on a new one).
    internal Action Close { get; init; } = () => { };
    public string Id { get; } = id;
    public string Kind { get; } = kind;
    public string Name { get; } = name;
    readonly SemaphoreSlim writing = new(1, 1);

    internal async Task SendAsync(JsonObject message)
    {
        var line = Encoding.UTF8.GetBytes(message.ToJsonString() + "\n"); // compact JSON has no raw newlines
        await writing.WaitAsync();
        try { await output.WriteAsync(line); await output.FlushAsync(); }
        finally { writing.Release(); }
    }
}

/// This device's end of Link: says hello on every connection, sends the whole document after the other side's hello,
/// and hands each `sync` it receives to `Received`. Connections are made and accepted by the caller.
public sealed class LinkNode(string id, string kind, string name)
{
    public string Id { get; } = id;
    public const int Version = 1;
    const int MaxLine = 8 << 20;

    /// The whole sync document to send (called off the UI thread).
    public Func<JsonObject> Document { get; set; } = () => [];
    /// Another device's entries arrived (called off the UI thread).
    public Action<LinkPeer, JsonObject>? Received { get; set; }
    /// A device connected or left, or a sync went out.
    public event Action? Changed;
    public DateTime? LastSync { get; private set; }

    readonly Dictionary<string, LinkPeer> peers = [];
    public List<LinkPeer> Peers { get { lock (peers) return [.. peers.Values]; } }
    public bool IsConnected(string peerId) { lock (peers) return peers.ContainsKey(peerId); }

    /// Talks over one connection (either direction) until it closes. The caller disposes the streams.
    public async Task RunAsync(Stream input, Stream output, CancellationToken stop = default)
    {
        LinkPeer? peer = null;
        var unnamed = new LinkPeer("", "", "", output);
        try
        {
            await unnamed.SendAsync(new JsonObject { ["type"] = "hello", ["id"] = Id, ["kind"] = kind, ["name"] = name, ["v"] = Version });
            await foreach (var line in Lines(input, stop))
            {
                JsonObject? msg; try { msg = JsonNode.Parse(line) as JsonObject; } catch (System.Text.Json.JsonException) { msg = null; }
                if (msg?["type"] is not JsonValue tv || !tv.TryGetValue<string>(out var type)) continue;
                if (type == "hello" && peer is null)
                {
                    string S(string k) => msg[k] is JsonValue v && v.TryGetValue<string>(out var s) ? s : "";
                    var v = msg["v"] is JsonValue vv && vv.TryGetValue<int>(out var n) ? n : 0;
                    var theirs = S("id");
                    if (v != Version || theirs.Length == 0 || theirs == Id) return;
                    // a device that connects again replaces its old connection, which may be dead without our knowing
                    LinkPeer? old;
                    lock (peers)
                    {
                        peers.TryGetValue(theirs, out old);
                        peer = peers[theirs] = new LinkPeer(theirs, S("kind"), S("name"), output) { Close = () => { input.Dispose(); output.Dispose(); } };
                    }
                    old?.Close();
                    Changed?.Invoke();
                    await SendSyncAsync(peer);
                }
                else if (type == "sync" && peer is not null && msg["entries"] is JsonObject entries)
                {
                    LastSync = DateTime.Now;
                    Received?.Invoke(peer, entries);
                    Changed?.Invoke();
                }
                // anything else (play, party…, or a newer app's messages) is ignored
            }
        }
        catch (Exception e) when (e is IOException or ObjectDisposedException or OperationCanceledException or InvalidOperationException) { }
        finally
        {
            if (peer is not null) { lock (peers) { if (peers.GetValueOrDefault(peer.Id) == peer) peers.Remove(peer.Id); } Changed?.Invoke(); }
        }
    }

    /// Sends the whole document to every connected device.
    public async Task SendSyncAsync()
    {
        foreach (var p in Peers) { try { await SendSyncAsync(p); } catch (Exception e) when (e is IOException or ObjectDisposedException or InvalidOperationException) { } }
    }
    async Task SendSyncAsync(LinkPeer p)
    {
        await p.SendAsync(new JsonObject { ["type"] = "sync", ["entries"] = Document() });
        LastSync = DateTime.Now;
        Changed?.Invoke();
    }

    /// Newline-delimited lines, UTF-8. A line over 8 MB ends the connection.
    static async IAsyncEnumerable<string> Lines(Stream input, [System.Runtime.CompilerServices.EnumeratorCancellation] CancellationToken stop)
    {
        var buf = new byte[64 * 1024]; var line = new MemoryStream();
        while (true)
        {
            int n = await input.ReadAsync(buf, stop);
            if (n == 0) yield break;
            int start = 0;
            for (int i = 0; i < n; i++)
            {
                if (buf[i] != (byte)'\n') continue;
                line.Write(buf, start, i - start); start = i + 1;
                var text = Encoding.UTF8.GetString(line.GetBuffer(), 0, (int)line.Length); line.SetLength(0);
                if (text.Trim().Length > 0) yield return text;
            }
            line.Write(buf, start, n - start);
            if (line.Length > MaxLine) yield break;
        }
    }
}
